use utf8;
package Libki::Schema::DB::Result::IdentityProvider;

# Created by DBIx::Class::Schema::Loader
# DO NOT MODIFY THE FIRST PART OF THIS FILE

=head1 NAME

Libki::Schema::DB::Result::IdentityProvider

=cut

use strict;
use warnings;

use Moose;
use MooseX::NonMoose;
use MooseX::MarkAsMethods autoclean => 1;
extends 'DBIx::Class::Core';

=head1 COMPONENTS LOADED

=over 4

=item * L<DBIx::Class::InflateColumn::DateTime>

=item * L<DBIx::Class::TimeStamp>

=item * L<DBIx::Class::EncodedColumn>

=item * L<DBIx::Class::Numeric>

=back

=cut

__PACKAGE__->load_components(
  "InflateColumn::DateTime",
  "TimeStamp",
  "EncodedColumn",
  "Numeric",
);

=head1 TABLE: C<identity_providers>

=cut

__PACKAGE__->table("identity_providers");

=head1 ACCESSORS

=head2 id

  data_type: 'integer'
  is_auto_increment: 1
  is_nullable: 0

=head2 instance

  data_type: 'varchar'
  is_nullable: 1
  size: 32

NULL makes the provider available on every instance

=head2 code

  data_type: 'varchar'
  is_nullable: 0
  size: 32

used in the login and redirect URLs

=head2 description

  data_type: 'varchar'
  is_nullable: 0
  size: 191

shown on the log in button

=head2 issuer

  data_type: 'varchar'
  is_nullable: 0
  size: 191

OpenID Connect issuer, discovery is read from issuer/.well-known/openid-configuration

=head2 client_id

  data_type: 'varchar'
  is_nullable: 0
  size: 191

=head2 client_secret

  data_type: 'text'
  is_nullable: 0

=head2 scope

  data_type: 'varchar'
  default_value: 'openid email profile'
  is_nullable: 0
  size: 191

=head2 enabled

  data_type: 'tinyint'
  default_value: 1
  is_nullable: 0

=head2 require_verified_email

  data_type: 'tinyint'
  default_value: 1
  is_nullable: 0

refuse ID tokens without email_verified, turn off for providers that never send it

=cut

__PACKAGE__->add_columns(
  "id",
  { data_type => "integer", is_auto_increment => 1, is_nullable => 0 },
  "instance",
  { data_type => "varchar", is_nullable => 1, size => 32 },
  "code",
  { data_type => "varchar", is_nullable => 0, size => 32 },
  "description",
  { data_type => "varchar", is_nullable => 0, size => 191 },
  "issuer",
  { data_type => "varchar", is_nullable => 0, size => 191 },
  "client_id",
  { data_type => "varchar", is_nullable => 0, size => 191 },
  "client_secret",
  { data_type => "text", is_nullable => 0 },
  "scope",
  {
    data_type => "varchar",
    default_value => "openid email profile",
    is_nullable => 0,
    size => 191,
  },
  "enabled",
  { data_type => "tinyint", default_value => 1, is_nullable => 0 },
  "require_verified_email",
  { data_type => "tinyint", default_value => 1, is_nullable => 0 },
);

=head1 PRIMARY KEY

=over 4

=item * L</id>

=back

=cut

__PACKAGE__->set_primary_key("id");

=head1 UNIQUE CONSTRAINTS

=head2 C<instance_code>

=over 4

=item * L</instance>

=item * L</code>

=back

=cut

__PACKAGE__->add_unique_constraint("instance_code", ["instance", "code"]);

=head1 RELATIONS

=head2 identity_provider_domains

Type: has_many

Related object: L<Libki::Schema::DB::Result::IdentityProviderDomain>

=cut

__PACKAGE__->has_many(
  "identity_provider_domains",
  "Libki::Schema::DB::Result::IdentityProviderDomain",
  { "foreign.identity_provider_id" => "self.id" },
  { cascade_copy => 0, cascade_delete => 0 },
);

=head2 identity_provider_users

Type: has_many

Related object: L<Libki::Schema::DB::Result::IdentityProviderUser>

=cut

__PACKAGE__->has_many(
  "identity_provider_users",
  "Libki::Schema::DB::Result::IdentityProviderUser",
  { "foreign.identity_provider_id" => "self.id" },
  { cascade_copy => 0, cascade_delete => 0 },
);


# Created by DBIx::Class::Schema::Loader v0.07053 @ 2026-11-23 17:16:13
# DO NOT MODIFY THIS OR ANYTHING ABOVE! md5sum:hKw++l8g24Mo7ynS8qoaYg


# You can replace this text with custom code or comments, and it will be preserved on regeneration
__PACKAGE__->meta->make_immutable;
1;
