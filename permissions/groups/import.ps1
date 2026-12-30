###################################################################
# HelloID-Conn-Prov-Target-Ysis-Permissions-Groups-Import
# PowerShell V2
###################################################################

# Enable TLS1.2
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

#region functions
function Resolve-YsisError {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]
        $ErrorObject
    )
    process {
        $httpErrorObj = [PSCustomObject]@{
            ScriptLineNumber = $ErrorObject.InvocationInfo.ScriptLineNumber
            Line             = $ErrorObject.InvocationInfo.Line
            ErrorDetails     = $ErrorObject.Exception.Message
            FriendlyMessage  = $ErrorObject.Exception.Message
        }
        if (-not [string]::IsNullOrEmpty($ErrorObject.ErrorDetails.Message)) {
            $httpErrorObj.ErrorDetails = $ErrorObject.ErrorDetails.Message
        }
        elseif ($ErrorObject.Exception.GetType().FullName -eq 'System.Net.WebException') {
            if ($null -ne $ErrorObject.Exception.Response) {
                $streamReaderResponse = [System.IO.StreamReader]::new($ErrorObject.Exception.Response.GetResponseStream()).ReadToEnd()
                if (-not [string]::IsNullOrEmpty($streamReaderResponse)) {
                    $httpErrorObj.ErrorDetails = $streamReaderResponse
                }
            }
        }
        try {
            $errorDetailsObject = ($httpErrorObj.ErrorDetails | ConvertFrom-Json)
            if ($errorDetailsObject.PSObject.Properties.Name -contains 'scimType') {
                $httpErrorObj.ErrorDetails = "Message: $($errorDetailsObject.detail), type: $($errorDetailsObject.scimType)"
                $httpErrorObj.FriendlyMessage = "$($errorDetailsObject.detail), type: $($errorDetailsObject.scimType)"
            }
            elseif (-not [string]::IsNullOrEmpty($errorDetailsObject.detail)) {
                $httpErrorObj.FriendlyMessage = "$($errorDetailsObject.detail)"
            }
        }
        catch {
            $httpErrorObj.FriendlyMessage = $httpErrorObj.ErrorDetails
        }
        Write-Output $httpErrorObj
    }
}

function Invoke-YsisRestMethod {
    # Executes the web request with a retry on 503. Ysis returns 503 with a Retry-After header when the ward data is temporarily unavailable
    # Without the retry, one temporary 503 on one of the groups would fail the complete import
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [hashtable]
        $Splat,

        [int]
        $MaxRetries = 3
    )
    process {
        $attempt = 0
        while ($true) {
            try {
                $response = Invoke-RestMethod @Splat
                return $response
            }
            catch {
                $attempt++
                if ($_.Exception.Response.StatusCode -ne 503 -or $attempt -gt $MaxRetries) {
                    throw $_
                }

                $retryAfterSeconds = 5
                try {
                    $retryAfterHeader = $_.Exception.Response.Headers.GetValues('Retry-After') | Select-Object -First 1
                    $parsedSeconds = 0
                    if ([int]::TryParse("$retryAfterHeader", [ref]$parsedSeconds) -and $parsedSeconds -gt 0 -and $parsedSeconds -le 60) {
                        $retryAfterSeconds = $parsedSeconds
                    }
                }
                catch {
                    # No (valid) Retry-After header, use the default
                    $retryAfterSeconds = 5
                }
                Write-Information "Ysis ward data is temporarily unavailable (503). Retry [$attempt/$MaxRetries] after [$retryAfterSeconds] seconds"
                Start-Sleep -Seconds $retryAfterSeconds
            }
        }
    }
}
#endregion functions

try {
    Write-Information 'Starting Ysis group permission entitlement import'

    # Requesting authorization token
    $splatRequestToken = @{
        Uri     = "$($actionContext.Configuration.AuthUrl)/oauth/token"
        Method  = 'POST'
        Body    = @{
            client_id     = $($actionContext.Configuration.ClientID)
            client_secret = $($actionContext.Configuration.ClientSecret)
            scope         = 'scim'
            grant_type    = 'client_credentials'
            audience      = 'gerimedica-ext'
        }
        Verbose = $false
    }

    $responseAccessToken = Invoke-RestMethod @splatRequestToken

    $headers = [System.Collections.Generic.Dictionary[string, string]]::new()
    $headers.Add('Authorization', "Bearer $($responseAccessToken.access_token)")
    $headers.Add('Accept', 'application/json; charset=utf-8')
    $headers.Add('Content-Type', 'application/scim+json')

    # Get all groups (returned without members, filtering, sorting and pagination are not supported)
    $splatGroupsParams = @{
        Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/Groups"
        Method      = 'GET'
        Headers     = $headers
        ContentType = 'application/scim+json;charset=UTF-8'
        Verbose     = $false
    }
    $responseGroups = Invoke-YsisRestMethod -Splat $splatGroupsParams

    if ($responseGroups.PSObject.Properties.Name -contains 'Resources') {
        $groups = $responseGroups.Resources
    }
    else {
        $groups = $responseGroups
    }
    Write-Information "Retrieved [$(($groups | Measure-Object).Count)] Ysis groups"

    foreach ($group in $groups) {
        # Get single group to retrieve its members
        $splatGroupParams = @{
            Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/Groups/$($group.id)"
            Method      = 'GET'
            Headers     = $headers
            ContentType = 'application/scim+json;charset=UTF-8'
            Verbose     = $false
        }
        $responseGroup = Invoke-YsisRestMethod -Splat $splatGroupParams

        [array]$members = @($responseGroup.members | Where-Object { -not [string]::IsNullOrEmpty($_.value) } | Select-Object -ExpandProperty value)

        $permission = @{
            PermissionReference = @{
                Reference = $group.id
            }
            AccountReferences   = $null
        }

        # The code below splits a list of permission members into batches
        # Each batch is assigned to $permission.AccountReferences and the permission object will be returned to HelloID for each batch
        # Ensure batching is based on the number of account references to prevent exceeding the maximum limit of 500 account references per batch
        $batchSize = 500
        for ($i = 0; $i -lt ($members | Measure-Object).Count; $i += $batchSize) {
            $permission.AccountReferences = $members[$i..([Math]::Min($i + $batchSize - 1, $members.Count - 1))]
            Write-Output $permission
        }
    }
    Write-Information 'Ysis group permission entitlement import completed'
}
catch {
    $ex = $PSItem
    if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {
        $errorObj = Resolve-YsisError -ErrorObject $ex
        Write-Warning "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
        Write-Error "Could not import Ysis group permission entitlements. Error: $($errorObj.FriendlyMessage)"
    }
    else {
        Write-Warning "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
        Write-Error "Could not import Ysis group permission entitlements. Error: $($ex.Exception.Message)"
    }
}
