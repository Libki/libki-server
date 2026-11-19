package Libki::Controller::Administration::Login;
use Moose;
use namespace::autoclean;

use JSON qw(to_json);
use Libki::OIDC;

BEGIN { extends 'Catalyst::Controller'; }

=head1 NAME

LibkiServer::Controller::Admin::Login - Catalyst Controller

=head1 DESCRIPTION

Catalyst Controller.

=head1 METHODS

=cut

=head2 index

Login logic

=cut

sub index : Path : Args(0) {
    my ( $self, $c ) = @_;

    # Get the username and password from form
    my $username  = $c->request->params->{username};
    my $password  = $c->request->params->{password};
    my $submitted = $c->request->params->{submitted} || 0;

    my $instance = $c->instance;

    # If the username and password values were found in form
    if ( $username && $password ) {

        # Attempt to log the user in
        if (
            $c->authenticate(
                {
                    username => $username,
                    password => $password,
                    instance => $instance,
                }
            )
          )
        {
            $c->model('DB::Statistic')->create(
                {
                    action     => 'ADMIN_LOGIN',
                    created_on => $c->now,
                    instance   => $c->instance,
                    session_id => $c->sessionid,
                    username   => $username,
                }
            );

            # If successful, then let them use the application
            $c->response->redirect(
                $c->uri_for(
                    $c->controller('Administration')->action_for('index')
                )
            );
            return;
        }
        else {

            # Set an error message
            $c->stash( error => "BAD_LOGIN" );
        }
    }
    else {
        if ($submitted) {

            # Set an error message
            $c->stash( error => "EMPTY_LOGIN" );
        }
    }

    # If either of above don't work out, send to the login page
    $c->stash(
        template               => 'administration/login.tt',
        CustomJsAdministration => $c->setting('CustomJsAdministration'),
        identity_providers     => [ Libki::OIDC::providers($c) ],
        oidc_error             => $c->request->params->{oidc_error},
    );
}

=head2 oidc

Logs a staff member in through an OpenID Connect identity provider. The first
request sends the browser to the provider, which sends it back to this same URL.

=cut

sub oidc : Local : Args(1) {
    my ( $self, $c, $code ) = @_;

    my $params = $c->request->params;

    my $provider = Libki::OIDC::provider( $c, $code );

    # A provider always sends back state, an error without state still must not start over
    my $is_callback = defined $params->{state} || defined $params->{error};

    my $user = eval {
        die "unknown_provider\n" unless $provider;

        unless ($is_callback) {
            $c->response->redirect( Libki::OIDC::authorization_url( $c, $provider ) );
            return;
        }

        my $claims = Libki::OIDC::claims_from_callback( $c, $provider, $params );

        Libki::OIDC::user_for_claims( $c, $provider, $claims );
    };

    if ( my $error = $@ ) {
        chomp $error;

        unless ( $error =~ /\A[a-z_]+\z/ ) {
            $c->log->error("OIDC log in failed: $error");
            $error = 'failed';
        }

        $c->response->redirect( $c->uri_for( '/administration/login', { oidc_error => $error } ) );
        return;
    }

    return unless $user;

    delete $c->session->{oidc_pending};

    # A new session id keeps a session set up before log in from being reused after it
    $c->change_session_id;

    $c->set_authenticated( $c->find_user( { id => $user->id } ) );

    $c->model('DB::Statistic')->create(
        {
            action     => 'ADMIN_LOGIN',
            created_on => $c->now,
            instance   => $c->instance,
            session_id => $c->sessionid,
            username   => $user->username,
            info       => to_json( { identity_provider => $provider->code } ),
        }
    );

    $c->response->redirect( $c->uri_for( $c->controller('Administration')->action_for('index') ) );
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
