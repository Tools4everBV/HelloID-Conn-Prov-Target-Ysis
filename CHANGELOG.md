# Change Log

All notable changes to this project will be documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com), and this project adheres to [Semantic Versioning](https://semver.org).

## [3.0.0] - 17-12-2026

> [!WARNING]
> **Version 3.0.0 introduces a breaking change in the authentication method with Ysis.**  
> The authentication is migrated from CAS to Auth0.

### Added
- `AuthUrl` configuration setting to select the Ysis authentication environment
- Migration guide

### Changed
- New SCIM Authentication Method: tokens are requested from `/oauth/token` on `AuthUrl` with the audience `gerimedica-ext`

### Fixed
- Uniqueness error detection in create also matches the `ysisInitials` message text used before Ysis 1.16

## [2.1.1] - 14-08-2026

### Fixed

- Updated uniqueness error detection in create to match on SCIM `scimType` instead of specific error message text

## [2.1.0] - 09-06-2026

### Added
- Import scripts

### Changed
- Scripts for field mapping none support
- `Write-Verbose` to `Write-Information` 
- `$config` to `$actionContext.Configuration`
- `$person` to `$personContext.Person`

### Removed
- Debug toggle


## [2.0.4] - 18-03-2025

### Changed

- Fix: removed nested trycatch improved auditlogging

## [2.0.3] - 30-07-2024

### Fixed

- Fix audit log line in create

## [2.0.2] - 24-07-2024

### Added

- User scripts updated, adds permission scripts

### Fixed

- Fixes after implementation

## [2.0.1] - 26-03-2024

### Changed

- Feature changes after implementation

## [2.0.0] - 06-02-2024

This is the second release.

### Added

- New powershell connector

### Changed

- Changes after first implementation
- 
## [1.0.0] - 16-10-2023

This is the initial release.