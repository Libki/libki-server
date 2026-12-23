# Changelog
All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]
### Added
- staff can log in to the administration interface through OpenID Connect identity providers such as Google or Microsoft Entra, Libki users can be created on first log in for allowed email domains
- Identity providers page and /api/v2/identity_providers endpoints for superadmins to manage the identity providers of their instance and unlink users from them
- script/administration/identity_provider.pl to manage identity providers shared by every instance

## [5.4.2] [r26.12]

### Added
- support for multiple Libki Print Managers on isolated networks

### Fixed
- tightened admin login return codes
- tightened SIP/LDAP authentication checks

## [5.4.1] [r26.08.04]

### Fixed
- extending session doesn't add to allotment
- daily minutes not showing in users table
- cron fails when a Location is closed
- custom JS not applied to login pages

## [r26.08.03]

### Changed
- Koha SIP response update for 25.05

### Fixed 
- automatic time extension giving message even if no time was extended

## [r26.08.02]

### Fixed
- client shutdown not working non-zero values
- datatables fail silently when session is expired

## [r26.08.01]

### Added
- ability to remotely drop client without shutting down

### Changed
- Truncate filenames on print reciept confirmation message

### Fixed
- manual time extension going past closing hours
- advanced rules not getting applied to users without allotments
- session logout button

## [5.4.0] [r26.08]
### Added
- Clients API V2 endpoint for unlocking a locked session
- Printer Price Check endpoint in Client V1_0, to support Libki Client 2.4's print dialog
- Show Time Remaining in splash or tray added to Client Behavior Settings
- Send a 'print job printed' message to a current Client Session (if extant)

### Changed
- updated Client table to use Clients API V2 endpoints
- renamed 'unlock' endpoint to 'autologin'
- limit deletion of Clients to superadmins
- prevent browser translator from translating printer and client names on public side
- truncation print job filenames to 32 in table view

### Fixed
- Fix turn on, turn off and restart all Clients buttons
- support for when Clients have undefined Locations
- if ReservationTimeout unset, prevent libki.pl from failing
- idempotency to v5.x table creation commands
- anchor print job file name parsing for number of copies
- requre Net::LDAP before use
- guard against missing printer configuration in public pages

## [5.3.1] [r26.05]
### Added
- good-faith migration script from Closing Hours to Locations Hours
- "print job received" message to Clients on successful print upload from Client
- optional 'location' attribute to printer configuration that tells print job's for that printer to associate with that location instead of the uploading Clients location (good for web uploads)
- Health check endpoints

### Changed
- Allotments associated with Location ID, not code

### Fixed
 - login to admin page properly redirects to /admininstration instead of /public now
 - libki.pl changes necessary
 - statistics logging for auto-released print jobs
 - unit tests to run properly for new structures; t/controller_API-Client-v1_0.t now sets hours intervals for it's test location

## [5.3.0]
### Added
 - Locations are now hierarchical
 - Multiple open/close hours intervals can be associated with a Location for each day of the week
 - Exceptions for specific dates can also have multiple open/close hours intervals
 - Hours intervals can be indicated as 'reservable' or not
 - Locations subroutines for "hours_for_date" and "is_open" that inherit from ancestor locations if intervals unset
 - replace Libki::Hours::minutes_until_closing with Locations->minutes_until_closed(); negative values no longer returned if the closing time has passed
 - API V2 endpoints for
   - Locations
   - Clients
   - Sessions
 - Client Status filter on left menu of Clients tab in admin, including "in use"
 - ClientTimeWarningFrequency setting

### Changed
 - Locations can have a parent Location
 - Clients are now associated with Location by ID, not the string of the name
 - Split Clients and Sessions tabs in admin UI, and point them at API/V2 endpoints for data
 - Action buttons on Clients and Sessions are part of the table, no longer only appearing on hover
 - Clients and Sessions data tables filter locally, not server-side
 - Locations filtering on Clients and Sessions tables is hierarchical and on the left (instead of pills at the top)
 - Client table does not auto-refresh, while Sessions table does
 - Client Type filter moved to left menu (if more than 1 type defined)
 - public reservations page also has hierarchical Locations filtering, if enabled
 - public URLs can take Location ID as a path (public/:id, public/printing/:id) to pre-filter Location menu
 - POD improvements for API/V2

### Fixed
 - give Alpine tests more time to launch
 - print statistics logging
 - setting Gratis Print balance for SIP-created users
 - logging of print release debug message
 - age comparison error

### Removed
 - Hours.pm
 - link to Closing hours page in menu
 - 'Cancel Reservation' button on all Clients, even that don't have reservations

## [5.2.3] [r26.03]
### Added
- Print statistics
- LIBKI_SESSION_TIMEOUT environment variable

### Changed
- Remove sorting options from unsortable client table columns

### Fixed
- Dockerfile.alpine and associated GitHub actions
- string boundaries on public printing page
- Dark mode for responsive tables

## [5.2.2] [r26.02]
### Added
- Czech language support
- Free Prints feature (grant users pages or funds for printing on a recurring basis)

### Changed
- Updated Debian Dockerfile to minideb:trixie as base (Perl 5.40)

### Fixed
- Dockerfile warnings
- added ghostscript as required module (to allow Print Station to fetch thumbnails)

## [5.2.1]
### Added
- Message to self-registered guests on client with username/password (one-time message)
- Option in printer auto-release to differentiate between Client uploads and Web uploads
- API v2 (just for transactions so far)
- Stripe payments
- Config option to disable the display of the clients on the public webpage

### Changed
- Auto-extend goes up to next reservation (plus gap)
- Set resource limits on default docker-compose
- Remove "experimental" phrasing from non-PDF web print

### Fixed
- Default ReservationGap to 0
- API issues resulting from transaction table introduction
- Typo in Libki banner
- Quotes around filenames in HTTP headers

## [5.2.0]
### Added
- Ability to instantly save changes to print jobs from public interface
- Finanical Transactions table (replacing static users.funds field)
- Add link to Admin interface to public page if user is admin

### Changed
- removed users.funds field in DB; functions in User.pm now do the calculation within transactions

## [5.1.0] [r25.12]
### Added
- SIP2 Telnet
- ability to download History as CSV
- date range filter to History
- option to expire remaining guest pass time on logout
- type filter to Client list (if more than 1 type available)
- Hungarian translation
- view PDF option to public interface
- option to auto-cancel reservations if the patron has already logged into a client with X minutes
- self-hosted Font Awesome

### Changed
- upgraded Catalyst Runtime (which improves UTF-8 support)
- Perl 5.40 compatibility
- improved WOL feature
- only display printer selection if there are multiple printers
- hide 'reserved' and 'from' columns if Reservations are not used
- hide Locations filter if only 1 Location configured
- improved Docker Compose deployment
- fixed Norwegian and Portuguese translations in DataTables

## [5.0.0] [r25.05]
### Added
- return 'filename' for print jobs

### Changed
- Upgraded to DataTables 2.2.2; uses new parameters for sort/search/etc, and responds with DataTables 2 data structure

## [4.9.0]
### Added
- Add passwordless mode support to Print Manager authentication api

## [4.7.9]
### Added
- Add passwordless mode support to Print Manager authentication api

## [4.7.8]
### Added
- Settings api for Print Manager

## [4.7.7]
### Added
- Get and store network info from clients, requires client version 2.2.27 or greater

## [4.7.6] [r23.07]
### Added
- Delete print jobs and files when the associated user is deleted #314

## [4.7.5]
### Changed
- Only display server version to logged in administrators

## [4.7.4]
### Added
- Add client version to client API generated statistics, and to the log generated by client registration

## [4.7.3] [r23.05.01]
### Added
- Send default values for ClientTimeNotificationFrequency and ClientTimeWarningThreshold

## [4.7.2] [r23.05]
### Fixed
- Fix Libki server crashes when a pdf with an owner password is uploaded via the patron self server web based printing #298

## [4.7.1]
### Added
- Fix bug for closing hours where a pm time initially show am in the label
- Add server version to the bottom of the administration area

## [4.7.0]
### Added
- Add new SIP config option hold_notification. Defaults to enabled, set to 0 to disable

## [4.6.0] [r23.04]
### Added
- Add passwordless mode that supports SIP and regular logins

## [4.5.0] [r23.03]
### Added
- Add basic prometheus metrics for counting sessions, clients and logins ( in addition to default metrics )
- Add ability to set client logo URL, height and width from the server

## [4.4.0] [r22.11]
### Added
- Add logging of actions of Admin Client API ( restart clients, turn off clients, modify time, etc )
- Added auto-release option for print management, can be set on a per-printer basis
- Log when a user or group of users is deleted
### Changed
- Move internet connectivity sites list to a server side setting

## [4.3.0] [r22.08]
### Added
- Client will now disable ability for patron to log in if the client is disabled from the server 
- Add Libki Print Manager support for print management
- Add setting to control if administrators can view user print job files
- Add ability to choose how to display user for first reservation
- Add installer for Debian Bullseye
- Add ability to select date and time format for display
- Hide option to turn on clients unless wake on lan mac address have been defined
- Add ability for patron to 'resume' a session they were in if the computer has crashed instead of logging out
- Add ability to auto-prefix cardnumbers entered by patrons
- Add client name to the 'Make reservation' dialog
- Add logging to database with built in log viewer
- Add ability to use a template for guess passes using Template Toolkit syntax
- Add automatic print dialog for batch guest passes
- Add ability to change both session and allotment minutes at the same time from the Clients table "Modify time" button
- Add the ability to send a Qt Style Sheet to the Libki client so it can be given custom styling easily
- Add ability to set custom text for Terms of Service on the message and in the "Show Details" section
- Libki server automatically redirects to login page when the patron is logged out via a timeout
- Add ability to select a printer at release time for web-based self service
- Added automatic dark mode. If your broswer is set to dark mode, Libki will honor it.
### Fixed
- Users getting incorrect session times when logging in before a reservation #210
- Fix age limit bug
- Disallow invalid hour/minute selections based on current sessions
- Fix ReservationShowDisabled = Disabled acting like ReservationShowDisabled = Anonymous
- Prevent SIP auth from deleting local users by checking the user's creation_source field
- Make completed print jobs selected printer updated in web print release if changed elsewhere
- Fixed closing hours calculation for automatic shutdown
- Make client behavior without reservations hide the reservation column, not the session minutes column
### Removed
- Removed Google Cloud Print support for print management

## [4.2.4] [r20.11]
### Added
- Add users.creation_source field to tell how a given user was created ( local, SIP, LDAP, etc )
- Add ability to have separate minutes allotments per-location for each user
- Add ability to remotely shutdown, restart, and wake-on-lan clients
- Add ability to set a gap between reservations to give librarians time to disinfect computers between uses
- Add Norwegian translation

### Changed
- Removed use of local unixtime for calculations, resolves issues where the server timezone differs from the Libki timezone
- Users can no longer delete themselves #162
- Add the possibility to use the client for sending wake on LAN packets
- Administrator can now place a reservation for a patron that's never been authenticated when using SIP #192

## [4.2.3] - 2020-05-28
### Added
- Add ability for a user to temporarily lock session. This feature is off by default and is enabled via a server setting. Requires Libki client 2.2.0 or later.

## [4.2.3] - 2020-05-28
### Changed
- Switch clients table to new DataTables api to reference columns by key/value in order to:
- Enable translation of client statuses ( Online, Offline, Suspended )

## [4.2.2] - 2020-05-28
### Changed
- Changed styling of the table toolbars

## [4.2.1] - 2020-05-28
### Added
- Add the ability to set a user category for guests.

## [4.2.0] - 2020-05-27
### Added
- Add ability to remotely log a Libki client in as a guest from the admin interface. Feature requires client version 2.1.0 or later.
### Changed
- Updated Swedish translation for the new remote unlock feature.

## [4.1.1] - 2020-05-27
### Changed
- Updated Swedish translation.

## [4.1.0] - 2020-05-20
### Added
- Add client status field. Rather than delete clients from the database when they no longer respond, the new client status field is set to "offline" which is functionally equivilent. Clients may also be suspended to take them out of use without shutting down the Libki client. New buttons have been added to toggle between suspended and online, and to delete offline clients permanently.

## [4.0.1] - 2020-05-06
### Added
- Add ability to set expiration for troublemaker setting, adds modal with build in notes editor ( for existing user notes ).
- Begin using semantic versioning for Libki Server ( version has been fixed at 0.01 since the move to Perl Catalyst ).
- Bump server version to 4.0.0 to indicate breaking changes with r19.08. Before this, Libki Server was considered to be on version 3 since the addition of multi-tenancy.
- Update install.sh to support Ubuntu 20.04
### Removed
- Removed the system setting GuestPassFile from the database, the feature hasn't existed for a long time now. It was replaced with the ability to print batch guest passes on demand directly from the web browser.

## [4.0.0] - 2020-05-05
### Changed
- Release last version of Libki Server 0.01 as part of Libki r20.05.
