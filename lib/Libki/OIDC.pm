package Libki::OIDC;

use Modern::Perl;

use Crypt::JWT  qw(decode_jwt);
use Crypt::PRNG qw(random_bytes_b64u);
use Digest::SHA qw(sha256);
use JSON        qw(from_json);
use LWP::UserAgent;
use MIME::Base64 qw(decode_base64url encode_base64 encode_base64url);
use URI;
use URI::Escape qw(uri_escape);

# How long a log in started at the provider stays valid, in seconds
our $PENDING_LIFETIME = 600;

# How long a provider's discovery document and keys are reused, in seconds
our $CACHE_LIFETIME = 300;

# How long a provider that could not be reached is not tried again, in seconds
our $FAILURE_LIFETIME = 60;

our $user_agent;

# Documents fetched from providers by URL, each worker keeps its own
our %cache;

=head1 NAME

Libki::OIDC - Staff log in through OpenID Connect identity providers

=head1 DESCRIPTION

An identity provider belongs to one instance, or to every instance when its
instance is NULL. A provider set up for an instance replaces a global
provider with the same code, a disabled one turns the global provider off
for the instance.

Providers must use https. Setting the LIBKI_OIDC_ALLOW_HTTP environment
variable also allows http, for development with a local provider.

Every function that fails dies with a short error code followed by a
newline, the details are written to the log.

=head1 FUNCTIONS

=head2 providers

Returns the enabled identity providers for the current instance.

    my @providers = Libki::OIDC::providers($c);

=cut

sub providers {
    my ($c) = @_;

    my @providers
        = $c->model('DB::IdentityProvider')->search( { instance => [ $c->instance, undef ] } );

# Disabled providers are kept until here so a disabled instance provider still replaces the global one
    my %provider_by_code;
    foreach my $provider (@providers) {
        next if $provider_by_code{ $provider->code } && !defined $provider->instance;
        $provider_by_code{ $provider->code } = $provider;
    }

    return sort { $a->description cmp $b->description }
        grep { $_->enabled } values %provider_by_code;
}

=head2 url_allowed

Returns true if a provider URL may be used, only https unless LIBKI_OIDC_ALLOW_HTTP is set.

    my $allowed = Libki::OIDC::url_allowed($url);

=cut

sub url_allowed {
    my ($url) = @_;

    my $scheme = URI->new( $url // q{} )->scheme // q{};

    return $scheme eq 'https' || ( $scheme eq 'http' && $ENV{LIBKI_OIDC_ALLOW_HTTP} );
}

=head2 provider

Returns the enabled identity provider with the given code for the current instance.

    my $provider = Libki::OIDC::provider( $c, $code );

=cut

sub provider {
    my ( $c, $code ) = @_;

    my ($provider) = grep { $_->code eq $code } providers($c);

    return $provider;
}

=head2 redirect_uri

Returns the URL the provider sends the browser back to. It must be registered with the provider.

=cut

sub redirect_uri {
    my ( $c, $provider ) = @_;

    return $c->uri_for( '/administration/login/oidc', $provider->code )->as_string;
}

=head2 authorization_url

Returns the provider URL that starts a log in, and remembers the state, nonce and
PKCE verifier for the callback in the session.

=cut

sub authorization_url {
    my ( $c, $provider ) = @_;

    my $discovery = discover( $c, $provider );

    my $state         = random_bytes_b64u(32);
    my $nonce         = random_bytes_b64u(32);
    my $code_verifier = random_bytes_b64u(32);

    my $pending = $c->session->{oidc_pending} ||= {};

    # Log ins that were started but never finished would otherwise pile up in the session
    foreach my $key ( keys %$pending ) {
        delete $pending->{$key} if $pending->{$key}->{created} < time - $PENDING_LIFETIME;
    }

    $pending->{$state} = {
        provider      => $provider->code,
        nonce         => $nonce,
        code_verifier => $code_verifier,
        created       => time,
    };

    my $uri = URI->new( $discovery->{authorization_endpoint} );
    $uri->query_form(
        $uri->query_form,
        response_type         => 'code',
        client_id             => $provider->client_id,
        redirect_uri          => redirect_uri( $c, $provider ),
        scope                 => $provider->scope,
        state                 => $state,
        nonce                 => $nonce,
        code_challenge        => encode_base64url( sha256($code_verifier) ),
        code_challenge_method => 'S256',
    );

    return $uri->as_string;
}

=head2 claims_from_callback

Checks the state the provider sent back, exchanges the code for tokens and returns
the claims of the verified ID token.

    my $claims = Libki::OIDC::claims_from_callback( $c, $provider, $c->request->params );

=cut

sub claims_from_callback {
    my ( $c, $provider, $params ) = @_;

    # Deleting the state makes it single use
    my $pending = delete $c->session->{oidc_pending}->{ $params->{state} // q{} };

    _fail( $c, $provider, 'invalid_state', 'state is missing, unknown or expired' )
        unless $pending
        && $pending->{provider} eq $provider->code
        && $pending->{created} >= time - $PENDING_LIFETIME;

    _fail(
        $c,
        $provider,
        'provider_error',
        sprintf(
            'provider returned %s: %s', $params->{error}, $params->{error_description} // q{}
        )
    ) if $params->{error};

    _fail( $c, $provider, 'token_failed', 'callback has no code' ) unless $params->{code};

    my $discovery = discover( $c, $provider );

    my %form = (
        grant_type    => 'authorization_code',
        code          => $params->{code},
        redirect_uri  => redirect_uri( $c, $provider ),
        code_verifier => $pending->{code_verifier},
    );

    # client_secret_basic is the default when the provider does not list its methods
    my @headers;
    my $auth_methods = $discovery->{token_endpoint_auth_methods_supported};
    if ( !$auth_methods || grep { $_ eq 'client_secret_basic' } @$auth_methods ) {
        my $credentials = join q{:}, map { uri_escape($_) } $provider->client_id,
            $provider->client_secret;
        push @headers, Authorization => 'Basic ' . encode_base64( $credentials, q{} );
    }
    else {
        $form{client_id}     = $provider->client_id;
        $form{client_secret} = $provider->client_secret;
    }

    my $response = _user_agent()->post( $discovery->{token_endpoint}, \%form, @headers );
    _fail(
        $c,
        $provider,
        'token_failed',
        sprintf(
            'token request failed: %s %s', $response->status_line, $response->decoded_content
        )
    ) unless $response->is_success;

    my $tokens = eval { from_json( $response->decoded_content ) } || {};
    _fail( $c, $provider, 'token_failed', 'token response has no id_token' )
        unless $tokens->{id_token};

    my ($header) = split /\./, $tokens->{id_token};
    my $key_id   = ( eval { from_json( decode_base64url($header) ) } || {} )->{kid};

    my $jwks = _get_json( $c, $provider, $discovery->{jwks_uri} );

    # The provider has changed its keys since they were fetched
    $jwks = _get_json( $c, $provider, $discovery->{jwks_uri}, 1 )
        if defined $key_id && !grep { ( $_->{kid} // q{} ) eq $key_id } @{ $jwks->{keys} // [] };

    # A provider with a single key may leave the key id out of the token
    my @keys = defined $key_id ? ( [ kid_keys => $jwks ] ) : map { [ key => $_ ] }
        @{ $jwks->{keys} // [] };

    my $claims;
    foreach my $key (@keys) {
        $claims = eval {
            decode_jwt(
                token => $tokens->{id_token},
                @$key,
                accepted_alg => qr/^(?:RS|PS|ES)(?:256|384|512)$/,
                verify_iss   => $discovery->{issuer},
                verify_aud   => $provider->client_id,
                verify_exp   => 1,
                leeway       => 60,
            );
        };
        last if $claims;
    }
    _fail( $c, $provider, 'token_failed', "ID token is not valid: $@" ) unless $claims;

    _fail( $c, $provider, 'token_failed', 'ID token nonce does not match' )
        unless ( $claims->{nonce} // q{} ) eq $pending->{nonce};

    _fail( $c, $provider, 'token_failed', 'ID token azp is not our client id' )
        if defined $claims->{azp} && $claims->{azp} ne $provider->client_id;

    _fail( $c, $provider, 'token_failed', 'ID token has no sub' ) unless $claims->{sub};

    return $claims;
}

=head2 user_for_claims

Returns the Libki user for verified ID token claims. The user is found by the
link to the provider, then by username matching the email address, and is created
when the domain rule allows it. Only enabled users with the admin role are returned.

    my $user = Libki::OIDC::user_for_claims( $c, $provider, $claims );

=cut

sub user_for_claims {
    my ( $c, $provider, $claims ) = @_;

    my $email = lc( $claims->{email} // q{} );

    # Microsoft Entra never sends email_verified, so a provider can be set to do without it
    my $email_verified = $claims->{email_verified};
    my $email_is_verified
        = defined $email_verified
        ? $email_verified && $email_verified ne 'false'
        : !$provider->require_verified_email;
    _fail( $c, $provider, 'email_not_verified', "email '$email' is missing or not verified" )
        unless $email && $email_is_verified;

    my ($domain) = $email =~ /\A[^\@]+\@([^\@]+)\z/;
    _fail( $c, $provider, 'email_not_verified', "email '$email' is not valid" ) unless $domain;

    my @rules  = $provider->identity_provider_domains->all;
    my ($rule) = grep { lc( $_->domain ) eq $domain } @rules;
    ($rule) = grep { $_->domain eq q{*} } @rules unless $rule;
    _fail( $c, $provider, 'domain_not_allowed', "no domain rule allows '$email'" ) unless $rule;

    my $instance = $c->instance;

    my $link = $c->model('DB::IdentityProviderUser')->search(
        {
            identity_provider_id => $provider->id,
            subject              => $claims->{sub},
            'user.instance'      => $instance,
        },
        { join => 'user' }
    )->single;

    my $user = $link ? $link->user : undef;

    unless ($user) {
        $user = $c->model('DB::User')->find( { instance => $instance, username => $email } );

        # A recycled email address must not take over an account linked to someone else
        _fail( $c, $provider, 'account_conflict',
            "user '$email' is already linked to a different subject" )
            if $user
            && $user->identity_provider_users->search( { identity_provider_id => $provider->id } )
            ->count;

        _fail( $c, $provider, 'not_registered', "no user '$email' and auto register is off" )
            unless $user || $rule->auto_register;

        $c->model('DB')->schema->txn_do(
            sub {
                $user ||= _create_user( $c, $email, $claims, $rule );

                $c->model('DB::IdentityProviderUser')->create(
                    {
                        identity_provider_id => $provider->id,
                        user_id              => $user->id,
                        subject              => $claims->{sub},
                    }
                );
            }
        );
    }

    _fail( $c, $provider, 'account_disabled', "user '" . $user->username . "' is not enabled" )
        unless $user->status eq 'enabled';

    _fail( $c, $provider, 'not_authorized',
        "user '" . $user->username . "' does not have the admin role" )
        unless $user->has_role('admin');

    return $user;
}

=head2 discover

Returns the provider's OpenID Connect discovery document.

=cut

sub discover {
    my ( $c, $provider ) = @_;

    my $issuer = $provider->issuer =~ s{/+\z}{}r;

    _fail( $c, $provider, 'provider_unavailable', "issuer '$issuer' does not use https" )
        unless url_allowed($issuer);

    my $discovery = _get_json( $c, $provider, "$issuer/.well-known/openid-configuration" );

    # The client secret and the keys tokens are checked with must not travel in the clear
    foreach my $endpoint (qw(authorization_endpoint token_endpoint jwks_uri)) {
        _fail( $c, $provider, 'provider_unavailable', "$endpoint does not use https" )
            unless url_allowed( $discovery->{$endpoint} );
    }

    _fail(
        $c,
        $provider,
        'provider_unavailable',
        sprintf(
            'discovery issuer "%s" does not match "%s"', $discovery->{issuer} // q{}, $issuer
        )
    ) unless ( $discovery->{issuer} // q{} ) =~ s{/+\z}{}r eq $issuer;

    return $discovery;
}

sub _create_user {
    my ( $c, $email, $claims, $rule ) = @_;

    my $now = $c->now;

    # Nobody knows this password, the user can only log in through the provider
    my $user = $c->model('DB::User')->create(
        {
            instance        => $c->instance,
            username        => $email,
            password        => random_bytes_b64u(32),
            status          => 'enabled',
            firstname       => $claims->{given_name}  // q{},
            lastname        => $claims->{family_name} // q{},
            creation_source => 'OIDC',
            created_on      => $now,
            updated_on      => $now,
        }
    );

    my @role_names = $rule->role eq 'superadmin' ? qw(admin superadmin) : qw(admin);
    foreach my $role ( $c->model('DB::Role')->search( { role => \@role_names } )->all ) {
        $c->model('DB::UserRole')->create( { user_id => $user->id, role_id => $role->id } );
    }

    return $user;
}

sub _get_json {
    my ( $c, $provider, $url, $skip_cache ) = @_;

    # Anyone can start a log in, without the cache each request would wait on the provider
    my $cached = $cache{$url};
    undef $cached if $cached && ( $skip_cache || $cached->{expires} < time );

    unless ($cached) {
        my $response = _user_agent()->get($url);

        my $data = $response->is_success ? eval { from_json( $response->decoded_content ) } : undef;

        $cached = $cache{$url}
            = ref $data eq 'HASH' ? { data => $data, expires => time + $CACHE_LIFETIME }
            : {
            error => $response->is_success ? "GET $url did not return JSON"
            : sprintf( 'GET %s failed: %s', $url, $response->status_line ),
            expires => time + $FAILURE_LIFETIME,
            };
    }

    _fail( $c, $provider, 'provider_unavailable', $cached->{error} ) if $cached->{error};

    return $cached->{data};
}

sub _user_agent {
    $user_agent ||= LWP::UserAgent->new( timeout => 5, agent => 'Libki' );

    return $user_agent;
}

sub _fail {
    my ( $c, $provider, $error, $detail ) = @_;

    $c->log->warn(
        sprintf(
            'OIDC log in with identity provider "%s" failed (%s): %s',
            $provider->code, $error, $detail
        )
    );

    die "$error\n";
}

1;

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
