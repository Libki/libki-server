package Libki::Controller::API::V2::IdentityProviders;

use Moose;
use namespace::autoclean;

use Libki::OIDC;

BEGIN { extends 'Catalyst::Controller::REST'; }

__PACKAGE__->config( default => 'application/json', );

=head1 NAME

Libki::Controller::API::V2::IdentityProviders - Catalyst Controller

=head1 DESCRIPTION

Superadmins manage the OpenID Connect identity providers of their instance.
Providers shared by every instance are managed with
script/administration/identity_provider.pl and are not listed here.
The client secret is never returned.

=head1 METHODS

=head2 base

Basis for identity provider endpoints, requires the superadmin role

=cut

sub base : Chained('/') PathPart('api/v2/identity_providers') CaptureArgs(0) {
    my ( $self, $c ) = @_;

    unless ( $c->user_exists
        && $c->user->instance eq $c->instance
        && $c->check_user_roles('superadmin') )
    {
        $self->status_forbidden( $c, message => 'access denied' );
        $c->detach;
    }
}

=head2 identity_providers

Base for actions on all identity providers

=cut

sub identity_providers : Chained('base') PathPart('') Args(0) ActionClass('REST') { }

=head2 identity_providers_GET

GET /api/v2/identity_providers

=cut

sub identity_providers_GET {
    my ( $self, $c ) = @_;

    my @providers = $c->model('DB::IdentityProvider')->search(
        { instance => $c->instance },
        {
            prefetch => 'identity_provider_domains',
            order_by => [ 'me.description', 'identity_provider_domains.domain' ],
        }
    );

    $self->status_ok( $c, entity => [ map { _serialize( $c, $_ ) } @providers ] );
}

=head2 identity_providers_POST

POST /api/v2/identity_providers

=cut

sub identity_providers_POST {
    my ( $self, $c ) = @_;

    my $params = $c->req->data || {};

    my $error = _validate( $params, 1 );
    return $self->status_bad_request( $c, message => $error ) if $error;

    my $provider;
    eval {
        $c->model('DB')->schema->txn_do(
            sub {
                $provider = $c->model('DB::IdentityProvider')->create(
                    {
                        instance      => $c->instance,
                        client_secret => $params->{client_secret},
                        _columns($params),
                    }
                );
                _set_domains( $provider, $params->{domains} );
            }
        );
    };
    return $self->status_bad_request( $c, message => _error_message( $c, $@ ) ) if $@;

    $self->status_created(
        $c,
        location => $c->req->uri . q{/} . $provider->id,
        entity   => _serialize( $c, $provider ),
    );
}

=head2 identity_provider

Finds one identity provider of this instance

=cut

sub identity_provider : Chained('base') PathPart('') CaptureArgs(1) {
    my ( $self, $c, $id ) = @_;

    # find() would only use the primary key and ignore the instance
    my $provider
        = $c->model('DB::IdentityProvider')
        ->search( { id => $id, instance => $c->instance } )
        ->single;

    unless ($provider) {
        $self->status_not_found( $c, message => 'Identity provider not found' );
        $c->detach;
    }

    $c->stash->{identity_provider} = $provider;
}

=head2 identity_provider_item

Actions on one identity provider

=cut

sub identity_provider_item : Chained('identity_provider') PathPart('') Args(0)
    ActionClass('REST') { }

=head2 identity_provider_item_GET

GET /api/v2/identity_providers/:id

=cut

sub identity_provider_item_GET {
    my ( $self, $c ) = @_;

    $self->status_ok( $c, entity => _serialize( $c, $c->stash->{identity_provider} ) );
}

=head2 identity_provider_item_PUT

PUT /api/v2/identity_providers/:id

The client secret is only changed when one is sent.

=cut

sub identity_provider_item_PUT {
    my ( $self, $c ) = @_;

    my $provider = $c->stash->{identity_provider};
    my $params   = $c->req->data || {};

    my $error = _validate( $params, 0 );
    return $self->status_bad_request( $c, message => $error ) if $error;

    eval {
        $c->model('DB')->schema->txn_do(
            sub {
                $provider->update(
                    {
                        _columns($params),
                        $params->{client_secret}
                        ? ( client_secret => $params->{client_secret} )
                        : (),
                    }
                );
                _set_domains( $provider, $params->{domains} );
            }
        );
    };
    return $self->status_bad_request( $c, message => _error_message( $c, $@ ) ) if $@;

    $self->status_ok( $c, entity => _serialize( $c, $provider ) );
}

=head2 identity_provider_item_DELETE

DELETE /api/v2/identity_providers/:id

=cut

sub identity_provider_item_DELETE {
    my ( $self, $c ) = @_;

    $c->stash->{identity_provider}->delete;

    $self->status_ok( $c, entity => { deleted => 1 } );
}

=head2 identity_provider_users

Users linked to one identity provider

=cut

sub identity_provider_users : Chained('identity_provider') PathPart('users') Args(0)
    ActionClass('REST') { }

=head2 identity_provider_users_GET

GET /api/v2/identity_providers/:id/users

=cut

sub identity_provider_users_GET {
    my ( $self, $c ) = @_;

    my @links = $c->stash->{identity_provider}->identity_provider_users->search(
        {},
        {
            prefetch => 'user',
            order_by => 'user.username',
        }
    );

    $self->status_ok(
        $c,
        entity => [
            map {
                {
                    user_id  => $_->user_id,
                    username => $_->user->username,
                    subject  => $_->subject,
                }
            } @links
        ]
    );
}

=head2 identity_provider_user

One user linked to an identity provider

=cut

sub identity_provider_user : Chained('identity_provider') PathPart('users') Args(1)
    ActionClass('REST') { }

=head2 identity_provider_user_DELETE

DELETE /api/v2/identity_providers/:id/users/:user_id

Unlinks the user, the next log in links the user found by email address again.

=cut

sub identity_provider_user_DELETE {
    my ( $self, $c, $user_id ) = @_;

    my $link
        = $c->stash->{identity_provider}
        ->identity_provider_users->search( { user_id => $user_id } )->single;

    return $self->status_not_found( $c, message => 'User is not linked' ) unless $link;

    $link->delete;

    $self->status_ok( $c, entity => { deleted => 1 } );
}

sub _columns {
    my ($params) = @_;

    return (
        code                   => $params->{code},
        description            => $params->{description},
        issuer                 => $params->{issuer},
        client_id              => $params->{client_id},
        scope                  => $params->{scope} || 'openid email profile',
        enabled                => $params->{enabled}                         ? 1 : 0,
        require_verified_email => ( $params->{require_verified_email} // 1 ) ? 1 : 0,
    );
}

sub _validate {
    my ( $params, $is_new ) = @_;

    return 'Code may only contain lower case letters, numbers and underscores'
        unless ( $params->{code} // q{} ) =~ /\A[a-z0-9_]{1,32}\z/;

    foreach my $field (qw(description issuer client_id)) {
        return "Missing $field" unless length( $params->{$field} // q{} );
    }

    return 'Issuer must be an https URL' unless Libki::OIDC::url_allowed( $params->{issuer} );

    return 'Missing client_secret' if $is_new && !$params->{client_secret};

    return 'Domains must be a list' unless ref( $params->{domains} // [] ) eq 'ARRAY';

    foreach my $domain ( @{ $params->{domains} // [] } ) {
        return 'Domain must be an email domain or *'
            unless ( $domain->{domain} // q{} ) =~ /\A(?:\*|[a-z0-9.-]+\.[a-z]+)\z/i;
        return 'Role must be admin or superadmin'
            unless ( $domain->{role} // q{} ) =~ /\A(?:admin|superadmin)\z/;
    }

    return;
}

sub _set_domains {
    my ( $provider, $domains ) = @_;

    $provider->identity_provider_domains->delete;

    foreach my $domain ( @{ $domains // [] } ) {
        $provider->create_related(
            'identity_provider_domains',
            {
                domain        => lc $domain->{domain},
                role          => $domain->{role},
                auto_register => $domain->{auto_register} ? 1 : 0,
            }
        );
    }
}

sub _serialize {
    my ( $c, $provider ) = @_;

    return {
        id                     => $provider->id,
        code                   => $provider->code,
        description            => $provider->description,
        issuer                 => $provider->issuer,
        client_id              => $provider->client_id,
        scope                  => $provider->scope,
        enabled                => $provider->enabled                ? \1 : \0,
        require_verified_email => $provider->require_verified_email ? \1 : \0,
        redirect_uri           => Libki::OIDC::redirect_uri( $c, $provider ),
        domains                => [
            map {
                {
                    domain        => $_->domain,
                    role          => $_->role,
                    auto_register => $_->auto_register ? \1 : \0,
                }
            } $provider->identity_provider_domains->all
        ],
    };
}

sub _error_message {
    my ( $c, $error ) = @_;

    return 'A domain is listed more than once'
        if $error =~ /Duplicate entry.*identity_provider_domain/i;
    return 'An identity provider with this code already exists' if $error =~ /Duplicate entry/i;

    # The statement and its values, which include the client secret, stay out of the log
    $c->log->error( "Saving an identity provider failed: " . $error =~ s{ \[for Statement.*}{}sr );

    return 'Unable to save identity provider';
}

=head1 AUTHOR

Kyle M Hall <kyle@kylehall.info>

=cut

=head1 LICENSE

This file is part of Libki.

Libki is free software: you can redistribute it and/or modify
it under the terms of the GNU Affero General Public License as
published by the Free Software Foundation, either version 3 of
the License, or (at your option) any later version.

Libki is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with Libki.  If not, see <http://www.gnu.org/licenses/>.

=cut

__PACKAGE__->meta->make_immutable;

1;
