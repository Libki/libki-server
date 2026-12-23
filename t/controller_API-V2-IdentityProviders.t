#!/usr/bin/env perl

use Modern::Perl;

use Test::More tests => 9;

use Catalyst::Test 'Libki';
use HTTP::Cookies;
use HTTP::Request::Common qw(DELETE GET POST);
use JSON                  qw(from_json to_json);
use URI;

use Libki;

my $instance = 'identity_providers_test';

# The https tests need the production rule, a development server may allow http
delete $ENV{LIBKI_OIDC_ALLOW_HTTP};

my $schema = Libki->new->model('DB')->schema;
$schema->storage->txn_begin;

my %role_id = map { $_->role => $_->id } $schema->resultset('Role')->all;

my $jar = HTTP::Cookies->new;

my %provider = (
    code          => 'google',
    description   => 'Google',
    issuer        => 'https://accounts.google.com',
    client_id     => 'client',
    client_secret => 'secret',
    enabled       => JSON::true,
    domains => [ { domain => 'Example.org', role => 'superadmin', auto_register => JSON::true } ],
);

subtest 'only superadmins can use the endpoints' => sub {
    plan tests => 2;

    is( browse( GET '/api/v2/identity_providers' )->code, 403, 'Anonymous request is refused' );

    log_in( create_user( 'identity_providers_admin', 'admin' ) );
    is( browse( GET '/api/v2/identity_providers' )->code, 403, 'Admin is refused' );
};

log_in( create_user( 'identity_providers_superadmin', 'admin', 'superadmin' ) );

my $id;

subtest 'create an identity provider' => sub {
    plan tests => 5;

    my $response = send_json( POST => '/api/v2/identity_providers', \%provider );
    my $created  = from_json( $response->decoded_content );
    $id = $created->{id};

    is( $response->code, 201, 'Provider is created' );
    ok( !exists $created->{client_secret}, 'Client secret is not returned' );
    is(
        $created->{redirect_uri},
        'http://localhost/administration/login/oidc/google',
        'Redirect URI is returned'
    );
    is_deeply(
        $created->{domains},
        [ { domain => 'example.org', role => 'superadmin', auto_register => JSON::true } ],
        'Domain rule is saved in lower case'
    );
    is( $schema->resultset('IdentityProvider')->find($id)->instance,
        $instance, 'Provider belongs to the instance' );
};

subtest 'invalid identity providers are refused' => sub {
    plan tests => 9;

    is(
        send_json(
            POST => '/api/v2/identity_providers',
            { %provider, code => 'other', issuer => 'http://idp.example.org' }
        )->code,
        400,
        'http issuer is refused'
    );

    is(
        send_json( POST => '/api/v2/identity_providers', { %provider, code => 'Not valid' } )->code,
        400,
        'Invalid code is refused'
    );
    is(
        send_json(
            POST => '/api/v2/identity_providers',
            { %provider, code => 'other', client_secret => q{} }
        )->code,
        400,
        'New provider without a client secret is refused'
    );
    is(
        send_json(
            POST => '/api/v2/identity_providers',
            { %provider, code => 'other', issuer => q{} }
        )->code,
        400,
        'Missing issuer is refused'
    );
    is(
        send_json(
            POST => '/api/v2/identity_providers',
            {
                %provider,
                code    => 'other',
                domains => [ { domain => 'not a domain', role => 'admin' } ]
            }
        )->code,
        400,
        'Invalid domain is refused'
    );
    is(
        send_json(
            POST => '/api/v2/identity_providers',
            {
                %provider,
                code    => 'other',
                domains => [ { domain => 'example.org', role => 'user' } ]
            }
        )->code,
        400,
        'Invalid role is refused'
    );
    is( send_json( POST => '/api/v2/identity_providers', \%provider )->code,
        400, 'Duplicate code is refused' );

    my $response = send_json(
        POST => '/api/v2/identity_providers',
        { %provider, code => 'other', description => 'x' x 300 }
    );
    is( $response->code, 400, 'Provider the database refuses is refused' );
    unlike( $response->decoded_content,
        qr/DBI|identity_providers/, 'Database error is not sent back' );
};

subtest 'update an identity provider' => sub {
    plan tests => 4;

    my $response = send_json(
        PUT => "/api/v2/identity_providers/$id",
        { %provider, description => 'Google Workspace', client_secret => q{}, domains => [] }
    );

    is( $response->code, 200, 'Provider is updated' );

    my $saved = $schema->resultset('IdentityProvider')->find($id);
    is( $saved->description,   'Google Workspace',   'Description is changed' );
    is( $saved->client_secret, 'secret',             'Empty client secret keeps the current one' );
    is( $saved->identity_provider_domains->count, 0, 'Domain rules are replaced' );
};

subtest 'verified email address can be made optional' => sub {
    plan tests => 3;

    is( $schema->resultset('IdentityProvider')->find($id)->require_verified_email,
        1, 'Verified email address is required when not sent' );

    my $response = send_json(
        PUT => "/api/v2/identity_providers/$id",
        { %provider, require_verified_email => JSON::false }
    );

    is( from_json( $response->decoded_content )->{require_verified_email},
        JSON::false, 'Setting is returned' );
    is( $schema->resultset('IdentityProvider')->find($id)->require_verified_email,
        0, 'Setting is saved' );
};

subtest 'unlink users from an identity provider' => sub {
    plan tests => 5;

    my $linked = create_user('identity_providers_linked@example.org');
    $schema->resultset('IdentityProviderUser')
        ->create( { identity_provider_id => $id, user_id => $linked->id, subject => 'subject-1' } );

    is_deeply(
        from_json( browse( GET "/api/v2/identity_providers/$id/users" )->decoded_content ),
        [
            {
                user_id  => $linked->id,
                username => 'identity_providers_linked@example.org',
                subject  => 'subject-1'
            }
        ],
        'Linked users are listed'
    );

    is( browse( DELETE "/api/v2/identity_providers/$id/users/" . $linked->id )->code,
        200, 'User is unlinked' );
    is( $linked->identity_provider_users->count, 0, 'Link is gone' );
    ok( $schema->resultset('User')->find( $linked->id ), 'User is kept' );
    is( browse( DELETE "/api/v2/identity_providers/$id/users/" . $linked->id )->code,
        404, 'User that is not linked is not found' );
};

subtest 'list identity providers of the instance' => sub {
    plan tests => 2;

    $schema->resultset('IdentityProvider')->create(
        {
            instance      => undef,
            code          => 'shared',
            description   => 'Shared',
            issuer        => 'https://idp.example.org',
            client_id     => 'client',
            client_secret => 'secret',
        }
    );

    my $providers = from_json( browse( GET '/api/v2/identity_providers' )->decoded_content );

    is_deeply( [ map { $_->{code} } @$providers ],
        ['google'], 'Only providers of the instance are listed' );
    ok( !exists $providers->[0]->{client_secret}, 'Client secret is not listed' );
};

subtest 'identity providers of other instances cannot be used' => sub {
    plan tests => 3;

    my $other = $schema->resultset('IdentityProvider')->create(
        {
            instance      => 'identity_providers_test_other',
            code          => 'google',
            description   => 'Other',
            issuer        => 'https://accounts.google.com',
            client_id     => 'client',
            client_secret => 'secret',
        }
    );

    is( browse( GET '/api/v2/identity_providers/' . $other->id )->code,
        404, 'Provider is not found' );
    is( browse( DELETE '/api/v2/identity_providers/' . $other->id )->code,
        404, 'Provider cannot be deleted' );
    is( browse( GET '/api/v2/identity_providers/' . $other->id . '/users' )->code,
        404, 'Users of the provider are not listed' );
};

subtest 'delete an identity provider' => sub {
    plan tests => 2;

    is( browse( DELETE "/api/v2/identity_providers/$id" )->code, 200, 'Provider is deleted' );
    ok( !$schema->resultset('IdentityProvider')->find($id), 'Provider is gone' );
};

$schema->storage->txn_rollback;

sub create_user {
    my ( $username, @roles ) = @_;

    my $user = $schema->resultset('User')->create(
        {
            instance => $instance,
            username => $username,
            password => 'identity_providers_password',
            status   => 'enabled',
        }
    );
    $schema->resultset('UserRole')->create( { user_id => $user->id, role_id => $role_id{$_} } )
        for @roles;

    return $user;
}

sub log_in {
    my ($user) = @_;

    $jar->clear;
    browse( POST '/administration/login',
        [ username => $user->username, password => 'identity_providers_password' ] );
}

sub send_json {
    my ( $method, $path, $data ) = @_;

    my $request = HTTP::Request->new(
        $method => $path,
        [ 'Content-Type' => 'application/json' ], to_json($data)
    );

    return browse($request);
}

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
