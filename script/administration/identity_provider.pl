#!/usr/bin/perl

use Modern::Perl;

use Getopt::Long::Descriptive;

use Libki;
use Libki::OIDC;

my ( $opt, $usage ) = describe_options(
    '%c %o',
    [
        'action' => hidden => {
            one_of => [
                [ 'list|l',       'list identity providers and their domains' ],
                [ 'save|s',       'add an identity provider, or update the one with this code' ],
                [ 'add-domain|a', 'add or update a domain rule of an identity provider' ],
                [ 'delete|d',     'delete an identity provider' ],
                [
                    'unlink|u',
                    'unlink a user from an identity provider so the next log in links them again'
                ],
            ],
            required => 1,
        }
    ],
    [],
    [
        'instance|i=s',
        'the instance of the identity provider, leave out for one shared by every instance'
    ],
    [ 'code|c=s',        'code of the identity provider, used in the redirect URI' ],
    [ 'description=s',   'shown on the log in button' ],
    [ 'issuer=s',        'OpenID Connect issuer, for example https://accounts.google.com' ],
    [ 'client-id=s',     'client id' ],
    [ 'client-secret=s', 'client secret' ],
    [ 'scope=s',         'scope, openid email profile when not set' ],
    [ 'enabled!',        'enable or disable the identity provider, new ones are enabled' ],
    [
        'require-verified-email!',
        'refuse ID tokens without email_verified, new providers require it, turn off for Microsoft Entra'
    ],
    [ 'domain=s', 'email domain for --add-domain, or * for any domain' ],
    [
        'role=s',
        'role given to users created by the domain rule, admin or superadmin',
        { default => 'admin' }
    ],
    [ 'auto-register', 'create a Libki user on first log in for the domain rule' ],
    [ 'username=s',    'username of the user to --unlink' ],
    [
        'user-instance=s',
        'only --unlink the user on this instance, for a provider shared by every instance'
    ],
    [],
    [ 'help|h', 'print usage message and exit', { shortcircuit => 1 } ],
);

print( $usage->text ), exit if $opt->help;

my $c = Libki->new();

my $providers = $c->model('DB::IdentityProvider');

if ( $opt->action eq 'list' ) {
    my $search = defined $opt->instance ? { instance => $opt->instance } : {};

    foreach my $provider ( $providers->search( $search, { order_by => [ 'instance', 'code' ] } ) ) {
        say sprintf(
            '%s (%s) instance: %s, issuer: %s, client id: %s, %s%s',
            $provider->code,
            $provider->description,
            $provider->instance // 'all',
            $provider->issuer,
            $provider->client_id,
            $provider->enabled                ? 'enabled' : 'disabled',
            $provider->require_verified_email ? q{}       : ', verified email not required'
        );
        foreach my $domain ( $provider->identity_provider_domains->all ) {
            say sprintf( '    %s: %s%s',
                $domain->domain, $domain->role, $domain->auto_register ? ', auto register' : q{} );
        }
    }

    exit;
}

die "--code is required\n" unless $opt->code;

my $provider = $providers->search( { instance => $opt->instance, code => $opt->code } )->single;

if ( $opt->action eq 'save' ) {

    # Only the options given are saved, the rest keep their current or default values
    my %columns = (
        description            => $opt->description,
        issuer                 => $opt->issuer,
        client_id              => $opt->client_id,
        client_secret          => $opt->client_secret,
        scope                  => $opt->scope,
        enabled                => defined $opt->enabled ? ( $opt->enabled ? 1 : 0 ) : undef,
        require_verified_email => defined $opt->require_verified_email
        ? ( $opt->require_verified_email ? 1 : 0 )
        : undef,
    );
    delete $columns{$_} for grep { !defined $columns{$_} } keys %columns;

    die "--issuer must be an https URL\n"
        if defined $columns{issuer} && !Libki::OIDC::url_allowed( $columns{issuer} );

    if ($provider) {
        $provider->update( \%columns );
        say 'Identity provider updated';
    }
    else {
        foreach my $required (qw(description issuer client_id client_secret)) {
            die "--" . ( $required =~ tr/_/-/r ) . " is required for a new identity provider\n"
                unless $columns{$required};
        }
        $providers->create( { instance => $opt->instance, code => $opt->code, %columns } );
        say 'Identity provider added';
    }

    exit;
}

die "No identity provider with code '" . $opt->code . "' for this instance\n" unless $provider;

if ( $opt->action eq 'add_domain' ) {
    die "--domain is required\n"               unless $opt->domain;
    die "--role must be admin or superadmin\n" unless $opt->role =~ /\A(?:admin|superadmin)\z/;

    $provider->identity_provider_domains->update_or_create(
        {
            domain        => lc $opt->domain,
            role          => $opt->role,
            auto_register => $opt->auto_register ? 1 : 0,
        },
        { key => 'identity_provider_domain' }
    );
    say 'Domain rule saved';
}
elsif ( $opt->action eq 'delete' ) {
    $provider->delete;
    say 'Identity provider deleted';
}
elsif ( $opt->action eq 'unlink' ) {
    die "--username is required\n" unless $opt->username;

    my $links = $provider->identity_provider_users->search(
        {
            'user.username' => $opt->username,
            defined $opt->user_instance ? ( 'user.instance' => $opt->user_instance ) : (),
        },
        { join => 'user' }
    );

    my $count = $links->count;
    $links->delete_all;
    say "Unlinked $count user(s)";
}

=head1 NAME

identity_provider.pl - Manage OpenID Connect identity providers for staff log in

=head1 SYNOPSIS

Add a provider every instance can use, then allow one email domain to log in with it:

    identity_provider.pl --save --code google --description Google \
        --issuer https://accounts.google.com --client-id ID --client-secret SECRET
    identity_provider.pl --add-domain --code google --domain example.org \
        --role superadmin --auto-register

Let a user whose identity at the provider was replaced log in again:

    identity_provider.pl --unlink --code google --username someone@example.org

Each instance's redirect URI, https://<instance host>/administration/login/oidc/<code>,
must be registered with the provider.

=head1 AUTHOR

Kyle M Hall <kyle@kylehall.info>

=cut

=head1 LICENSE

This file is part of Libki.

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU Affero General Public License as
published by the Free Software Foundation, either version 3 of the
License, or (at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU Affero General Public License for more details.

You should have received a copy of the GNU Affero General Public License
along with this program.  If not, see <http://www.gnu.org/licenses/>.

=cut
