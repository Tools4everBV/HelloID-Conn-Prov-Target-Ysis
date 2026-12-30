#####################################################
# HelloID-Conn-Prov-Target-Ysis-Import
# PowerShell V2
#####################################################

# Enable TLS1.2
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

#region functions
function ConvertTo-HelloIDAccount {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]
        $YsisAccount
    )
    process {
        $helloIDAccount = [PSCustomObject]@{
            id                   = $YsisAccount.id
            UserName             = $YsisAccount.userName
            Active               = $YsisAccount.active
            GivenName            = $YsisAccount.name.givenName
            FamilyName           = $YsisAccount.name.familyName
            Infix                = $YsisAccount.name.infix
            Gender               = $YsisAccount.gender
            Email                = ($YsisAccount.emails | Select-Object -First 1).value
            WorkPhone            = ($YsisAccount.phoneNumbers | Where-Object { $_.type -eq 'work' } | Select-Object -First 1).value
            MobilePhone          = ($YsisAccount.phoneNumbers | Where-Object { $_.type -eq 'mobile' } | Select-Object -First 1).value
            # Returned as the text TRUE or FALSE, equal to the value in the field mapping
            exportTimelineEvents = if ($null -ne $YsisAccount.exportTimelineEvents) { "$($YsisAccount.exportTimelineEvents)".ToUpper() } else { $null }
            YsisInitials         = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.ysisInitials
            Discipline           = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.discipline
            AgbCode              = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.agbCode
            Initials             = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.initials
            BigNumber            = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.bigNumber
            Position             = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.position
            Archived             = $YsisAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.archived
            EmployeeNumber       = $YsisAccount.'urn:ietf:params:scim:schemas:extension:enterprise:2.0:User'.employeeNumber
        }

        Write-Output $helloIDAccount
    }
}
#endregion functions

try {
    Write-Information 'Starting target account import'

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

    # All accounts are imported, also accounts without an employeeNumber. Archived accounts are not returned
    # Without a filter, Ysis returns the accounts in pages of at most 100 (startIndex and count)
    # The groups (wards) of the accounts are not needed here, so they are excluded from the response
    $pageSize = 100
    $startIndex = 1
    $importedAccounts = 0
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

        # Map the imported data to the account field mappings
        foreach ($account in $existingAccounts) {
            $helloIDAccount = ConvertTo-HelloIDAccount -YsisAccount $account

            # Only return the fields of the field mapping that are marked for import
            if ($null -ne $actionContext.ImportFields -and @($actionContext.ImportFields).Count -gt 0) {
                $data = $helloIDAccount | Select-Object -Property @($actionContext.ImportFields | Where-Object { $helloIDAccount.PSObject.Properties.Name -contains $_ })
            }
            else {
                $data = $helloIDAccount | Select-Object -Property * -ExcludeProperty Active, Archived
            }

            # Make sure the displayName has a value
            $displayName = (@($helloIDAccount.GivenName, $helloIDAccount.Infix, $helloIDAccount.FamilyName) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join ' '
            if ([string]::IsNullOrWhiteSpace($displayName)) {
                $displayName = $helloIDAccount.id
            }

            # Return the result
            Write-Output @{
                AccountReference = $helloIDAccount.id
                DisplayName      = $displayName
                UserName         = $helloIDAccount.UserName
                Enabled          = $helloIDAccount.Active
                Data             = $data
            }
        }
        $importedAccounts += $existingAccounts.Count
        $startIndex += $pageSize
    } while ($existingAccounts.Count -gt 0 -and $startIndex -le [int]$responseAccounts.totalResults)
    Write-Information "Imported [$importedAccounts] of [$($responseAccounts.totalResults)] Ysis accounts"
    Write-Information 'Target account import completed'
}
catch {
    $ex = $PSItem
    if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {

        if (-Not [string]::IsNullOrEmpty($ex.ErrorDetails.Message)) {
            Write-Information "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.ErrorDetails.Message)"
            Write-Error "Could not import account entitlements. Error: $($ex.ErrorDetails.Message)"
        }
        else {
            Write-Information "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
            Write-Error "Could not import account entitlements. Error: $($ex.Exception.Message)"
        }
    }
    else {
        Write-Information "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
        Write-Error "Could not import account entitlements. Error: $($ex.Exception.Message)"
    }
}