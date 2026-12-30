#########################################################
# HelloID-Conn-Prov-Target-Ysis-Permissions-Modules-Import
# PowerShell V2
#########################################################

# Enable TLS1.2
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

try {
    Write-Information 'Starting Ysis module permission entitlement import'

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
    $headers.Add('Content-Type', 'application/json')

    # All accounts are imported, the same scope as the account import. Archived accounts are not returned
    # Without a filter, Ysis returns the accounts in pages of at most 100 (startIndex and count)
    # The groups (wards) of the accounts are not needed here, so they are excluded from the response
    $pageSize = 100
    $startIndex = 1
    $retrievedAccounts = 0
    do {
        $splatParams = @{
            Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/users?excludedAttributes=groups&startIndex=$startIndex&count=$pageSize"
            Method      = 'GET'
            Headers     = $headers
            ContentType = 'application/json'
            Verbose     = $false
        }
        # The v3 endpoint returns a SCIM ListResponse, the accounts are in Resources
        $responseAccounts = Invoke-RestMethod @splatParams
        $existingAccounts = @($responseAccounts.Resources)

        # Each permission of an account is returned to HelloID directly, with the account reference as an array of one item
        foreach ($account in $existingAccounts) {
            foreach ($module in $account.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.modules) {
                if ([string]::IsNullOrEmpty($module)) {
                    continue
                }
                Write-Output @{
                    PermissionReference = @{
                        Reference = $module
                    }
                    AccountReferences   = @($account.id)
                }
            }
        }
        $retrievedAccounts += $existingAccounts.Count
        $startIndex += $pageSize
    } while ($existingAccounts.Count -gt 0 -and $startIndex -le [int]$responseAccounts.totalResults)
    Write-Information "Retrieved [$retrievedAccounts] Ysis accounts"
    Write-Information 'Ysis module permission entitlement import completed'
}
catch {
    $ex = $PSItem
    if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {

        if (-Not [string]::IsNullOrEmpty($ex.ErrorDetails.Message)) {
            Write-Information "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.ErrorDetails.Message)"
            Write-Error "Could not import permission entitlements. Error: $($ex.ErrorDetails.Message)"
        }
        else {
            Write-Information "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
            Write-Error "Could not import permission entitlements. Error: $($ex.Exception.Message)"
        }
    }
    else {
        Write-Information "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
        Write-Error "Could not import permission entitlements. Error: $($ex.Exception.Message)"
    }
}
