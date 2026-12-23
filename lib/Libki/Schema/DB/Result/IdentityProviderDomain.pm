use utf8;
package Libki::Schema::DB::Result::IdentityProviderDomain;

# Created by DBIx::Class::Schema::Loader
# DO NOT MODIFY THE FIRST PART OF THIS FILE

=head1 NAME

Libki::Schema::DB::Result::IdentityProviderDomain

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

=head1 TABLE: C<identity_provider_domains>

=cut

__PACKAGE__->table("identity_provider_domains");

=head1 ACCESSORS

=head2 id

  data_type: 'integer'
  is_auto_increment: 1
  is_nullable: 0

=head2 identity_provider_id

  data_type: 'integer'
  is_foreign_key: 1
  is_nullable: 0

=head2 domain

  data_type: 'varchar'
  is_nullable: 0
  size: 191

email domain allowed to log in, or * for any domain

=head2 role

  data_type: 'enum'
  default_value: 'admin'
  extra: {list => ["admin","superadmin"]}
  is_nullable: 0

role given to users created by this rule

=head2 auto_register

  data_type: 'tinyint'
  default_value: 0
  is_nullable: 0

create a Libki user on first log in if none exists

=cut

__PACKAGE__->add_columns(
  "id",
  { data_type => "integer", is_auto_increment => 1, is_nullable => 0 },
  "identity_provider_id",
  { data_type => "integer", is_foreign_key => 1, is_nullable => 0 },
  "domain",
  { data_type => "varchar", is_nullable => 0, size => 191 },
  "role",
  {
    data_type => "enum",
    default_value => "admin",
    extra => { list => ["admin", "superadmin"] },
    is_nullable => 0,
  },
  "auto_register",
  { data_type => "tinyint", default_value => 0, is_nullable => 0 },
);

=head1 PRIMARY KEY

=over 4

=item * L</id>

=back

=cut

__PACKAGE__->set_primary_key("id");

=head1 UNIQUE CONSTRAINTS

=head2 C<identity_provider_domain>

=over 4

=item * L</identity_provider_id>

=item * L</domain>

=back

=cut

__PACKAGE__->add_unique_constraint(
  "identity_provider_domain",
  ["identity_provider_id", "domain"],
);

=head1 RELATIONS

=head2 identity_provider

Type: belongs_to

Related object: L<Libki::Schema::DB::Result::IdentityProvider>

=cut

__PACKAGE__->belongs_to(
  "identity_provider",
  "Libki::Schema::DB::Result::IdentityProvider",
  { id => "identity_provider_id" },
  { is_deferrable => 1, on_delete => "CASCADE", on_update => "CASCADE" },
);


# Created by DBIx::Class::Schema::Loader v0.07053 @ 2026-11-19 18:15:12
# DO NOT MODIFY THIS OR ANYTHING ABOVE! md5sum:Owg4wu607jg8DLCWCIE4tQ


# You can replace this text with custom code or comments, and it will be preserved on regeneration
__PACKAGE__->meta->make_immutable;
1;
