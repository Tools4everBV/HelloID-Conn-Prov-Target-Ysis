# Ysis SCIM Auth0 Migration

## Summary

Gerimedica is migrating the Ysis authentication platform from CAS to Auth0.  
This impacts all SCIM and SAML integrations.

The current authentication flow using:

```powershell
/cas/oauth/token
```

must be replaced with:

```powershell
/oauth/token
```

In addition, the OAuth request now requires the `audience` parameter.

Reference: Gerimedica migration notice (Acceptance 1).

---

# Required Changes

## 1. Add `AuthUrl` to Custom Connector Configuration

Add the following configuration object to the custom connector configuration:

```json
{
  "key": "AuthUrl",
  "type": "select",
  "defaultValue": "https://auth.ysis.nl",
  "templateOptions": {
    "label": "AuthUrl",
    "description": "The Ysis authentication service. Choose the same environment as the BaseUrl.",
    "options": [
      {
        "value": "https://auth.ysis.nl",
        "label": "Production (https://auth.ysis.nl)"
      },
      {
        "value": "https://auth.acceptatie2.ysis.nl",
        "label": "Acceptance (https://auth.acceptatie2.ysis.nl)"
      },
      {
        "value": "https://auth.acceptatie1.ysis.nl",
        "label": "Test (https://auth.acceptatie1.ysis.nl)"
      }
    ],
    "required": true
  }
}
```

---

# 2. Update Connector Configuration

## Old Situation

- `ClientID` contained the old SCIM client name
- Authentication used the CAS endpoint
- No `audience` parameter was required

## New Situation

- `ClientID` becomes the OAuth Client ID received from Gerimedica
- `ClientSecret` becomes the new OAuth secret received from Gerimedica
- `AuthUrl` must be configured

### Acceptance

```text
https://auth.acceptatie2.ysis.nl
```

### Test

```text
https://auth.acceptatie1.ysis.nl
```

### Production (expected)

```text
https://auth.ysis.nl
```

---

# 3. Update All Scripts Using Ysis Authentication

All scripts requesting OAuth tokens must be updated.

## Old Implementation

```powershell
$splatRequestToken = @{
    Uri    = "$($actionContext.Configuration.BaseUrl)/cas/oauth/token"
    Method = 'POST'
    Body   = @{
        client_id     = $($actionContext.Configuration.ClientID)
        client_secret = $($actionContext.Configuration.ClientSecret)
        scope         = 'scim'
        grant_type    = 'client_credentials'
    }
}

$responseAccessToken = Invoke-RestMethod @splatRequestToken -Verbose:$false
```

---

## New Implementation

```powershell
$splatRequestToken = @{
    Uri    = "$($actionContext.Configuration.AuthUrl)/oauth/token"
    Method = 'POST'
    Body   = @{
        client_id     = $($actionContext.Configuration.ClientID)
        client_secret = $($actionContext.Configuration.ClientSecret)
        scope         = 'scim'
        grant_type    = 'client_credentials'
        audience      = 'gerimedica-ext'
    }
}

$responseAccessToken = Invoke-RestMethod @splatRequestToken -Verbose:$false
```

---

# 4. Update the Uniqueness Check in `create.ps1`

This change is separate from the authentication, but is required as well. Do not skip it when only the OAuth token request is migrated in an existing (customized) connector.

As of SCIM API version 1.16, Ysis returns a different error message when the Ysis initials are in use by an **archived** account:

```text
Cannot create user: ysisInitials 'X' matches an archived user whose userName is 'Y', ...
```

Connector versions up to and including 2.1.0 only recognize the old message (`A user with the 'ysisInitials'`). With these versions the iteration of the Ysis initials stops at an archived account and the _create_ action fails.

| Connector version    | Action                                               |
| -------------------- | ---------------------------------------------------- |
| 2.1.0 and lower      | Replace the condition in `create.ps1`                |
| 2.1.1                | Already matches on `type: uniqueness`, no action     |
| 3.0.0                | Already contains the new condition, no action        |
| 4.0.0 and higher     | Not applicable, uses the uniqueness check script     |

## Old Implementation (2.1.0 and lower)

```powershell
if ($_.Exception.Response.StatusCode -eq 'Conflict' -and $($errorObj.FriendlyMessage) -match "A user with the 'ysisInitials'") {
```

## New Implementation

```powershell
if ($_.Exception.Response.StatusCode -eq 'Conflict' -and (
        $errorObj.FriendlyMessage -match "type: uniqueness" -or           # Ysis 1.16+ (archived user) and newer messages with scimType
        $errorObj.FriendlyMessage -match "A user with the 'ysisInitials'" # Ysis before 1.16, message text only
    )) {
```

The text `type: uniqueness` is added by the function `Resolve-YsisError`. Check that this function in your `create.ps1` adds the `scimType` to the `FriendlyMessage`, otherwise the new condition does not match. The code can differ slightly per version, for example:

```powershell
if ($errorDetailsObject.PSObject.Properties.Name -contains 'scimType') {
    $httpErrorObj.ErrorDetails = "Message: $($errorDetailsObject.detail), type: $($errorDetailsObject.scimType)"
    $httpErrorObj.FriendlyMessage = "$($errorDetailsObject.detail), type: $($errorDetailsObject.scimType)"
}
```

## Enable `UpdateUsernameOnDelete`

> [!WARNING]
> As of SCIM API version 1.16, Ysis reactivates an archived account when the username, the Ysis initials and the discipline of a create request match that account. When `UpdateUsernameOnDelete` is disabled (default), an archived account keeps its username. If that username is reused for another person, the iteration of the Ysis initials can end up at the initials of the archived account. The new person then receives the archived account of someone else, while HelloID reports that the account is created.

This applies to connector versions up to and including 3.0.0:

- Enable `UpdateUsernameOnDelete` in the connector configuration. The username is then changed to the Ysis initials before the account is archived, so the old username can be reused safely. Versions 2.0.0 and 2.0.1 do not have this option, upgrade these versions first.
- Accounts that were archived while this option was disabled keep the risk. Do not reuse the username of these accounts for another person.

---

# Important Changes

## Replace CAS endpoint

Replace:

```powershell
/cas/oauth/token
```

With:

```powershell
/oauth/token
```

---

## Add audience parameter

Add:

```powershell
audience = 'gerimedica-ext'
```

to every OAuth token request.

---

# Important Note

Some scripts use:

```powershell
$actionContext.Configuration
```

while others use:

```powershell
$config
```

Please keep the existing variable structure already used in the script to minimize risk and maintain consistency.

---

# Migration Notes

According to Gerimedica:

- CAS authentication will be decommissioned
- Auth0 authentication becomes mandatory
- SCIM integrations must use OAuth2 Client Credentials flow
- Required OAuth parameter:

```text
audience = gerimedica-ext
```

---

# Acceptance Criteria

- [ ] `AuthUrl` added to custom connector configuration
- [ ] OAuth token requests updated to `/oauth/token`
- [ ] `audience = gerimedica-ext` added
- [ ] All Ysis scripts updated
- [ ] Uniqueness check in `create.ps1` updated (connector version 2.1.0 and lower)
- [ ] Create tested with Ysis initials that are in use by an archived account
- [ ] `UpdateUsernameOnDelete` enabled (connector version 3.0.0 and lower)
- [ ] Acceptance environment tested successfully
- [ ] Production configuration validated