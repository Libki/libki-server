package Libki::Controller::Administration;
use Moose;
use namespace::autoclean;
use Scalar::Util qw(looks_like_number);
use JSON qw(to_json);

BEGIN { extends 'Catalyst::Controller'; }

=head1 NAME

Libki::Controller::Administration - Catalyst Controller

=head1 DESCRIPTION

Catalyst Controller.

=head1 METHODS

=cut

=head2 index

=cut

sub index : Path : Args(0) {
    my ( $self, $c ) = @_;

    my $instance = $c->instance;

    my @locations = $c->model('DB::Location')->search(
        {
            instance => $instance,
        },
    )->get_column('code')->all();

    my @types = $c->model('DB::Client')->search(
        {
            instance => $instance,
        },
        {
            columns  => [qw/type/],
            distinct => 1
        }
    )->get_column('type')->all();

    my $viewer_config = $c->config->{'Libki::ScreenViewer'}
        || { enabled => 0, clients => {} };
    my $viewer_enabled = $viewer_config->{enabled}
        && $c->instance eq ( $viewer_config->{instance} // q{} );
    my @viewer_clients = $viewer_enabled
        ? sort keys %{ $viewer_config->{clients} || {} } : ();

    $c->stash(
        DefaultTimeAllowance   => $c->setting('DefaultTimeAllowance'),
        CustomJsAdministration => $c->setting('CustomJsAdministration'),
        PrinterConfiguration   => $c->setting('PrinterConfiguration'),
        ShowFirstLastNames     => $c->setting('ShowFirstLastNames'),
        UserCategories         => $c->setting('UserCategories'),
        GratisPrintingValue    => looks_like_number($c->setting('GratisPrintingValue')) ? $c->setting('GratisPrintingValue') : 0,
        locations              => \@locations,
        types                  => \@types,
        ScreenViewerEnabled => $viewer_enabled ? 1 : 0,
        ScreenViewerClientsJson => to_json(\@viewer_clients),
    );
}

=head2 auto

Check if there is an authorized user and, if not, forward to login page

=cut

# Note that 'auto' runs after 'begin' but before your actions and that
# 'auto's "chain" (all from application path to most specific class are run)
# See the 'Actions' section of 'Catalyst::Manual::Intro' for more info.
sub auto : Private {
    my ( $self, $c ) = @_;

    $c->stash(
        interface => 'administration',
        version   => $Libki::VERSION,
    );

    # Allow unauthenticated users to reach the login page.  This
    # allows unauthenticated users to reach any action in the Login
    # controller.  To lock it down to a single action, we could use:
    #   if ($c->action eq $c->controller('Login')->action_for('index'))
    # to only allow unauthenticated access to the 'index' action we
    # added above.
    if ( $c->controller eq $c->controller('Administration::Login') ) {
        return 1;
    }

    if ( $c->user_exists ) {
        if ( $c->user->instance ne $c->instance ) {
            $c->response->body('Unauthorized!!');
            $c->response->status(401);
            return 0;
        }
        if ( $c->check_user_roles('admin') ) {
            return 1;
        }
        else {
            $c->response->body('Unauthorized!');
            $c->response->status(401);
            return 0;
        }
    }
    else {    # If a user doesn't exist, force login
              # Redirect the user to the login page
        $c->response->redirect( $c->uri_for('/administration/login') );

        # Return 0 to cancel 'post-auto' processing and prevent use of application
        return 0;
    }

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
