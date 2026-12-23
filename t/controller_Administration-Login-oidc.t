#!/usr/bin/env perl

use Modern::Perl;

use Test::More tests => 18;

use Catalyst::Test 'Libki';
use Crypt::JWT qw(encode_jwt);
use Crypt::PK::RSA;
use Digest::SHA qw(sha256);
use HTTP::Cookies;
use HTTP::Request::Common;
use HTTP::Response;
use JSON         qw(from_json to_json);
use MIME::Base64 qw(decode_base64 encode_base64url);
use URI;

use Libki;
use Libki::OIDC;

my $instance      = 'oidc_test';
my $issuer        = 'https://idp.example.org';
my $client_id     = 'libki-client';
my $client_secret = 'libki-secret';

# Issuer whose discovery document sends the browser to an http endpoint
my $mixed_issuer = 'https://mixed.example.org';

# The https tests need the production rule, a development server may allow http
delete $ENV{LIBKI_OIDC_ALLOW_HTTP};

my $schema = Libki->new->model('DB')->schema;
$schema->storage->txn_begin;

my $signing_key = Crypt::PK::RSA->new;
$signing_key->generate_key(256);
my $jwk = $signing_key->export_key_jwk( 'public', 1 );
$jwk->{kid} = 'test-key';

my $other_key = Crypt::PK::RSA->new;
$other_key->generate_key(256);

# What the fake provider puts in the next ID token
my %token_claims;
my $token_signing_key;
my $last_token_request;

# What the fake provider serves, and how often each document was fetched
my @jwks_keys    = ($jwk);
my $token_key_id = 'test-key';
my $provider_down;
my %get_count;

$Libki::OIDC::user_agent = Test::FakeProvider->new;

my $provider = $schema->resultset('IdentityProvider')->create(
    {
        instance      => $instance,
        code          => 'test_idp',
        description   => 'Test IdP',
        issuer        => $issuer,
        client_id     => $client_id,
        client_secret => $client_secret,
    }
);
$provider->create_related( 'identity_provider_domains',
    { domain => 'example.org', role => 'superadmin', auto_register => 1 } );
$provider->create_related( 'identity_provider_domains',
    { domain => 'staff.example.org', role => 'admin', auto_register => 0 } );

my $admin_role = $schema->resultset('Role')->search( { role => 'admin' } )->single;

my $jar = HTTP::Cookies->new;

subtest 'log in page lists the identity providers of the instance' => sub {
    plan tests => 5;

    my %provider = ( issuer => $issuer, client_id => $client_id, client_secret => $client_secret );
    $schema->resultset('IdentityProvider')
        ->create(
        { %provider, instance => undef, code => 'shared_idp', description => 'Shared IdP' } );
    $schema->resultset('IdentityProvider')
        ->create(
        { %provider, instance => undef, code => 'test_idp', description => 'Replaced global IdP' }
        );
    $schema->resultset('IdentityProvider')->create(
        {
            %provider,
            instance    => 'oidc_test_other',
            code        => 'other_idp',
            description => 'Other IdP'
        }
    );
    $schema->resultset('IdentityProvider')->create(
        {
            %provider,
            instance    => $instance,
            code        => 'off_idp',
            description => 'Disabled IdP',
            enabled     => 0
        }
    );

    my $content = browse( GET '/administration/login' )->decoded_content;

    like( $content, qr/Log in with Test IdP/,   'Provider of the instance is listed' );
    like( $content, qr/Log in with Shared IdP/, 'Global provider is listed' );
    unlike(
        $content,
        qr/Replaced global IdP/,
        'Global provider with the code of an instance provider is not listed'
    );
    unlike( $content, qr/Other IdP/,    'Provider of another instance is not listed' );
    unlike( $content, qr/Disabled IdP/, 'Disabled provider is not listed' );
};

subtest 'log in starts at the provider' => sub {
    plan tests => 8;

    $jar->clear;
    my $authorization = start_login();
    my %query         = $authorization->query_form;

    is( $authorization->scheme . '://' . $authorization->host . $authorization->path,
        "$issuer/authorize", 'Browser is sent to the authorization endpoint' );
    is( $query{client_id},     $client_id, 'Client id is sent' );
    is( $query{response_type}, 'code',     'Code flow is used' );
    is(
        $query{redirect_uri},
        'http://localhost/administration/login/oidc/test_idp',
        'Redirect URI is sent'
    );
    is( $query{scope}, 'openid email profile', 'Scope is sent' );
    ok( $query{state} && $query{nonce}, 'State and nonce are sent' );
    is( $query{code_challenge_method}, 'S256', 'PKCE uses S256' );
    ok( $query{code_challenge}, 'PKCE challenge is sent' );
};

subtest 'first log in creates the user from the domain rule' => sub {
    plan tests => 12;

    $jar->clear;
    my $authorization = start_login();
    my %query         = $authorization->query_form;
    my $cookie_before = $jar->as_string;

    my $response = finish_login( $authorization, sub => 'subject-1', email => 'Staff@Example.org' );

    like( $response->header('Location'), qr{/administration/?\z}, 'Redirected to administration' );
    isnt( $jar->as_string, $cookie_before, 'Session id changed' );
    ok( browse( GET '/administration' )->is_success, 'Administration can be used' );

    my $user = $schema->resultset('User')
        ->find( { instance => $instance, username => 'staff@example.org' } );
    ok( $user, 'User is created with the email address as username' );
    is( $user->creation_source, 'OIDC',  'Creation source is OIDC' );
    is( $user->firstname,       'Staff', 'First name is set from the claims' );
    ok( $user->has_role('admin') && $user->has_role('superadmin'),
        'Roles come from the domain rule' );
    is( $user->identity_provider_users->single->subject,
        'subject-1', 'User is linked to the subject' );

    is( decode_base64( $last_token_request->{headers}->{Authorization} =~ s/\ABasic //r ),
        "$client_id:$client_secret", 'Client authenticates with client_secret_basic' );
    is( encode_base64url( sha256( $last_token_request->{form}->{code_verifier} ) ),
        $query{code_challenge}, 'PKCE verifier matches the challenge' );
    is(
        $last_token_request->{form}->{redirect_uri},
        'http://localhost/administration/login/oidc/test_idp',
        'Token request sends the redirect URI'
    );

    my $statistic
        = $schema->resultset('Statistic')
        ->search(
        { instance => $instance, action => 'ADMIN_LOGIN', username => 'staff@example.org' } )
        ->single;
    is( from_json( $statistic->info )->{identity_provider}, 'test_idp', 'Log in is recorded' );
};

subtest 'later log ins find the user by subject' => sub {
    plan tests => 2;

    my $response = login( sub => 'subject-1', email => 'renamed@example.org' );

    like( $response->header('Location'), qr{/administration/?\z}, 'Log in succeeds' );
    is( $schema->resultset('User')->search( { instance => $instance } )->count,
        1, 'No new user is created' );
};

subtest 'state can only be used once' => sub {
    plan tests => 2;

    $jar->clear;
    my $authorization = start_login();
    finish_login( $authorization, sub => 'subject-1' );

    is( oidc_error( finish_login( $authorization, sub => 'subject-1' ) ),
        'invalid_state', 'Used state is refused' );

    my $forged = URI->new('http://localhost/administration/login/oidc/test_idp');
    $forged->query_form( state => 'forged', code => 'test-code' );
    is( oidc_error( browse( GET $forged ) ), 'invalid_state', 'Unknown state is refused' );
};

subtest 'ID token must be valid' => sub {
    plan tests => 6;

    is( oidc_error( login( sub => 'subject-1', nonce => 'wrong' ) ),
        'token_failed', 'Wrong nonce is refused' );
    is( oidc_error( login( sub => 'subject-1', aud => 'someone-else' ) ),
        'token_failed', 'Wrong audience is refused' );
    is( oidc_error( login( sub => 'subject-1', iss => 'https://evil.example.org' ) ),
        'token_failed', 'Wrong issuer is refused' );
    is( oidc_error( login( sub => 'subject-1', exp => time - 3600 ) ),
        'token_failed', 'Expired token is refused' );
    is( oidc_error( login( sub => 'subject-1', azp => 'someone-else' ) ),
        'token_failed', 'Wrong authorized party is refused' );

    $token_signing_key = $other_key;
    is( oidc_error( login( sub => 'subject-1' ) ),
        'token_failed', 'Token signed by another key is refused' );
    $token_signing_key = undef;
};

subtest 'email address must be verified' => sub {
    plan tests => 5;

    is(
        oidc_error(
            login(
                sub            => 'subject-5',
                email          => 'unverified@example.org',
                email_verified => JSON::false
            )
        ),
        'email_not_verified',
        'email_verified false is refused'
    );
    is(
        oidc_error(
            login(
                sub            => 'subject-5',
                email          => 'unverified@example.org',
                email_verified => 'false'
            )
        ),
        'email_not_verified',
        'email_verified "false" is refused'
    );
    is(
        oidc_error(
            login( sub => 'subject-5', email => 'noclaim@example.org', email_verified => undef )
        ),
        'email_not_verified',
        'Missing email_verified is refused'
    );

    $provider->update( { require_verified_email => 0 } );
    like(
        login( sub => 'subject-5', email => 'noclaim@example.org', email_verified => undef )
            ->header('Location'),
        qr{/administration/?\z},
        'Missing email_verified is allowed when the provider does not require it'
    );
    is(
        oidc_error(
            login(
                sub            => 'subject-5',
                email          => 'noclaim@example.org',
                email_verified => JSON::false
            )
        ),
        'email_not_verified',
        'email_verified false is still refused when the provider does not require it'
    );
    $provider->update( { require_verified_email => 1 } );
};

subtest 'email domain must be allowed' => sub {
    plan tests => 1;

    is( oidc_error( login( sub => 'subject-6', email => 'someone@example.com' ) ),
        'domain_not_allowed', 'Domain without a rule is refused' );
};

subtest 'without auto register the user must already exist' => sub {
    plan tests => 3;

    is( oidc_error( login( sub => 'subject-2', email => 'new@staff.example.org' ) ),
        'not_registered', 'Unknown user is refused' );

    my $user = $schema->resultset('User')->create(
        {
            instance => $instance,
            username => 'new@staff.example.org',
            password => 'unused',
            status   => 'enabled',
        }
    );
    $schema->resultset('UserRole')->create( { user_id => $user->id, role_id => $admin_role->id } );

    like( login( sub => 'subject-2', email => 'new@staff.example.org' )->header('Location'),
        qr{/administration/?\z}, 'Existing user logs in' );
    is( $user->identity_provider_users->single->subject,
        'subject-2', 'Existing user is linked to the subject' );
};

subtest 'user linked to one subject is not taken over by another' => sub {
    plan tests => 3;

    is( oidc_error( login( sub => 'subject-3', email => 'new@staff.example.org' ) ),
        'account_conflict', 'Different subject with the same email address is refused' );

    my $user = $schema->resultset('User')
        ->find( { instance => $instance, username => 'new@staff.example.org' } );
    $user->identity_provider_users->delete;

    like( login( sub => 'subject-3', email => 'new@staff.example.org' )->header('Location'),
        qr{/administration/?\z}, 'Unlinked user logs in with the new subject' );
    is( $user->identity_provider_users->single->subject,
        'subject-3', 'Unlinked user is linked to the new subject' );
};

subtest 'disabled user cannot log in' => sub {
    plan tests => 1;

    my $user = $schema->resultset('User')
        ->find( { instance => $instance, username => 'new@staff.example.org' } );
    $user->update( { status => 'disabled' } );

    is( oidc_error( login( sub => 'subject-3', email => 'new@staff.example.org' ) ),
        'account_disabled', 'Disabled user is refused' );

    $user->update( { status => 'enabled' } );
};

subtest 'user without the admin role cannot log in' => sub {
    plan tests => 1;

    $schema->resultset('User')->create(
        {
            instance => $instance,
            username => 'patron@staff.example.org',
            password => 'unused',
            status   => 'enabled',
        }
    );

    is( oidc_error( login( sub => 'subject-4', email => 'patron@staff.example.org' ) ),
        'not_authorized', 'User without the admin role is refused' );
};

subtest 'only enabled providers of the instance can be used' => sub {
    plan tests => 3;

    is( oidc_error( browse( GET '/administration/login/oidc/missing_idp' ) ),
        'unknown_provider', 'Unknown code is refused' );
    is( oidc_error( browse( GET '/administration/login/oidc/other_idp' ) ),
        'unknown_provider', 'Provider of another instance is refused' );
    is( oidc_error( browse( GET '/administration/login/oidc/off_idp' ) ),
        'unknown_provider', 'Disabled provider is refused' );
};

subtest 'disabled provider of the instance turns off the global one' => sub {
    plan tests => 3;

    $schema->resultset('IdentityProvider')->create(
        {
            instance      => $instance,
            code          => 'shared_idp',
            description   => 'Shared IdP turned off',
            issuer        => $issuer,
            client_id     => $client_id,
            client_secret => $client_secret,
            enabled       => 0,
        }
    );

    my $content = browse( GET '/administration/login' )->decoded_content;
    unlike( $content, qr/Shared IdP/, 'Global provider is not listed' );
    like( $content, qr/Log in with Test IdP/, 'Other providers are still listed' );
    is( oidc_error( browse( GET '/administration/login/oidc/shared_idp' ) ),
        'unknown_provider', 'Global provider cannot be used' );
};

subtest 'providers must use https' => sub {
    plan tests => 5;

    my %provider
        = ( client_id => $client_id, client_secret => $client_secret, instance => $instance );
    $schema->resultset('IdentityProvider')->create(
        {
            %provider,
            code        => 'http_idp',
            description => 'HTTP',
            issuer      => 'http://idp.example.org'
        }
    );
    $schema->resultset('IdentityProvider')
        ->create(
        { %provider, code => 'mixed_idp', description => 'Mixed', issuer => $mixed_issuer } );

    $jar->clear;
    is( oidc_error( browse( GET '/administration/login/oidc/http_idp' ) ),
        'provider_unavailable', 'http issuer is refused' );
    is( $get_count{'http://idp.example.org/.well-known/openid-configuration'},
        undef, 'http issuer is not fetched' );
    is( oidc_error( browse( GET '/administration/login/oidc/mixed_idp' ) ),
        'provider_unavailable', 'http endpoint in the discovery document is refused' );

    ok( !Libki::OIDC::url_allowed('http://idp.example.org'), 'http is not allowed' );
    local $ENV{LIBKI_OIDC_ALLOW_HTTP} = 1;
    ok( Libki::OIDC::url_allowed('http://idp.example.org'), 'http is allowed for development' );
};

subtest 'error from the provider is reported' => sub {
    plan tests => 1;

    $jar->clear;
    my %query = start_login()->query_form;

    my $callback = URI->new('http://localhost/administration/login/oidc/test_idp');
    $callback->query_form( state => $query{state}, error => 'access_denied' );

    is( oidc_error( browse( GET $callback ) ), 'provider_error', 'Provider error is reported' );
};

subtest 'provider documents are cached' => sub {
    plan tests => 8;

    my $discovery_url = "$issuer/.well-known/openid-configuration";

    %Libki::OIDC::cache = ();
    %get_count          = ();
    login( sub => 'subject-1' );
    is( oidc_error( login( sub => 'subject-1' ) ), undef, 'Log in works from cached documents' );
    is( $get_count{$discovery_url},                1,     'Discovery document is fetched once' );
    is( $get_count{"$issuer/jwks"},                1,     'Keys are fetched once' );

    my $new_jwk = $other_key->export_key_jwk( 'public', 1 );
    $new_jwk->{kid}    = 'new-key';
    @jwks_keys         = ($new_jwk);
    $token_signing_key = $other_key;
    $token_key_id      = 'new-key';
    is( oidc_error( login( sub => 'subject-1' ) ),
        undef, 'Keys are fetched again for a token signed by a new key' );

    $token_key_id = undef;
    is( oidc_error( login( sub => 'subject-1' ) ),
        undef, 'Token without a key id is checked against the keys of the provider' );
    $token_signing_key = $signing_key;
    is( oidc_error( login( sub => 'subject-1' ) ),
        'token_failed', 'Token without a key id signed by another key is refused' );

    @jwks_keys         = ($jwk);
    $token_signing_key = undef;
    $token_key_id      = 'test-key';

    %Libki::OIDC::cache = ();
    %get_count          = ();
    $provider_down      = 1;
    $jar->clear;
    is( oidc_error( browse( GET '/administration/login/oidc/test_idp' ) ),
        'provider_unavailable', 'Provider that cannot be reached is reported' );
    browse( GET '/administration/login/oidc/test_idp' );
    is( $get_count{$discovery_url}, 1, 'Provider that failed is not tried again right away' );

    $provider_down      = 0;
    %Libki::OIDC::cache = ();
};

subtest 'password cannot be set for users created by a provider' => sub {
    plan tests => 1;

    login( sub => 'subject-1', email => 'staff@example.org' );
    my $user = $schema->resultset('User')
        ->find( { instance => $instance, username => 'staff@example.org' } );

    my $response = browse( POST '/administration/api/user/change_password',
        [ id => $user->id, password => 'new' ] );

    is( from_json( $response->decoded_content )->{message},
        'OIDC_USER_CHANGE_PASSWORD', 'Password change is refused' );
};

$schema->storage->txn_rollback;

sub browse {
    my ($request) = @_;

    $request->uri( URI->new_abs( $request->uri, 'http://localhost/' ) );
    $request->header( 'libki-instance' => $instance );
    $jar->add_cookie_header($request);

    my $response = request($request);
    $response->request($request);
    $jar->extract_cookies($response);

    return $response;
}

sub start_login {
    return URI->new( browse( GET '/administration/login/oidc/test_idp' )->header('Location') );
}

sub finish_login {
    my ( $authorization, %claims ) = @_;

    my %query = $authorization->query_form;

    %token_claims = (
        iss            => $issuer,
        aud            => $client_id,
        sub            => 'subject-1',
        email          => 'staff@example.org',
        email_verified => JSON::true,
        given_name     => 'Staff',
        family_name    => 'Member',
        nonce          => $query{nonce},
        iat            => time,
        exp            => time + 300,
        %claims,
    );
    delete $token_claims{$_} for grep { !defined $token_claims{$_} } keys %token_claims;

    my $callback = URI->new('http://localhost/administration/login/oidc/test_idp');
    $callback->query_form( state => $query{state}, code => 'test-code' );

    return browse( GET $callback );
}

sub login {
    my (%claims) = @_;

    $jar->clear;

    return finish_login( start_login(), %claims );
}

sub oidc_error {
    my ($response) = @_;

    my %query = URI->new( $response->header('Location') // q{} )->query_form;

    return $query{oidc_error};
}

package Test::FakeProvider;

sub new { return bless {}, shift }

sub get {
    my ( $self, $url ) = @_;

    $get_count{$url}++;

    return HTTP::Response->new(503) if $provider_down;

    my %documents = (
        "$issuer/.well-known/openid-configuration" => {
            issuer                                => $issuer,
            authorization_endpoint                => "$issuer/authorize",
            token_endpoint                        => "$issuer/token",
            jwks_uri                              => "$issuer/jwks",
            token_endpoint_auth_methods_supported =>
                [ 'client_secret_basic', 'client_secret_post' ],
        },
        "$issuer/jwks"                                   => { keys => \@jwks_keys },
        "$mixed_issuer/.well-known/openid-configuration" => {
            issuer                 => $mixed_issuer,
            authorization_endpoint => 'http://mixed.example.org/authorize',
            token_endpoint         => "$mixed_issuer/token",
            jwks_uri               => "$mixed_issuer/jwks",
        },
    );

    return HTTP::Response->new(404) unless $documents{$url};

    return HTTP::Response->new(
        200, 'OK',
        [ 'Content-Type' => 'application/json' ],
        JSON::to_json( $documents{$url} )
    );
}

sub post {
    my ( $self, $url, $form, %headers ) = @_;

    $last_token_request = { url => $url, form => $form, headers => \%headers };

    return HTTP::Response->new(404) unless $url eq "$issuer/token";

    my $id_token = Crypt::JWT::encode_jwt(
        payload       => \%token_claims,
        alg           => 'RS256',
        key           => $token_signing_key // $signing_key,
        extra_headers => { defined $token_key_id ? ( kid => $token_key_id ) : () },
    );

    return HTTP::Response->new(
        200, 'OK',
        [ 'Content-Type' => 'application/json' ],
        JSON::to_json(
            { access_token => 'access', token_type => 'Bearer', id_token => $id_token }
        )
    );
}
