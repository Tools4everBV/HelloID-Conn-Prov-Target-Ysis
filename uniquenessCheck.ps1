#################################################
# HelloID-Conn-Prov-Target-Ysis-UniquenessCheck
# PowerShell V2
#################################################

# Enable TLS1.2
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

## Configuration
# Primary Contract Calculation foreach employment
$sortableEndDate = { if ([string]::IsNullOrEmpty($_.EndDate)) { [datetime]::MaxValue } else { $_.EndDate } }

$firstProperty = @{ Expression = { $_.ComputedIsActive }; Descending = $true }
$secondProperty = @{ Expression = { $_.Details.Fte }; Descending = $true }
$thirdProperty = @{ Expression = { $_.Details.HoursPerWeek }; Descending = $true }
$fourthProperty = @{ Expression = { $_.Details.Sequence }; Descending = $true }
$fifthProperty = @{ Expression = $sortableEndDate ; Descending = $true }
$sixthProperty = @{ Expression = { $_.StartDate }; Descending = $false }
$seventhProperty = @{ Expression = { $_.ExternalId }; Descending = $false }

# Priority Calculation Order (High priority -> Low priority)
$splatSortObject = @{
    Property = @(
        $firstProperty,
        $secondProperty,
        $thirdProperty,
        $fourthProperty,
        $fifthProperty,
        $sixthProperty,
        $seventhProperty)
}

$disciplineSearchField = "JobTitleId" # fieldname in CSV
$disciplineSearchValueKey = { $_.Title.ExternalId }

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
        }
        catch {
            $httpErrorObj.FriendlyMessage = $httpErrorObj.ErrorDetails
        }
        Write-Output $httpErrorObj
    }
}
#endregion functions

try {
    # The uniqueness check only runs for the create action. YsisInitials is a required field
    $actionMessage = 'validating YsisInitials'
    $ysisInitials = $actionContext.Data.YsisInitials
    if ([string]::IsNullOrWhiteSpace($ysisInitials)) {
        throw 'YsisInitials is empty in the mapped account data. This is a required field'
    }

    $actionMessage = 'determining primary contract'
    [array]$desiredContracts = $personContext.Person.Contracts | Where-Object { $_.Context.InConditions -eq $true -or $actionContext.DryRun -eq $true }
    if ($desiredContracts.Count -lt 1) {
        throw "No contracts are in scope for person [$($personContext.Person.DisplayName)]"
    }
    $primaryContract = $desiredContracts | Sort-Object @splatSortObject | Select-Object -First 1

    $actionMessage = 'retrieving discipline mapping'
    $disciplineSearchValue = ($primaryContract | Select-Object $disciplineSearchValueKey).$disciplineSearchValueKey
    $mapping = Import-Csv "$($actionContext.Configuration.MappingFile)" -Delimiter ";" -Encoding Default
    [array]$mappedObject = $mapping | Where-Object { $_.$disciplineSearchField -eq $disciplineSearchValue }

    if ($mappedObject.Count -eq 0) {
        throw "No entry found in discipline mapping for title [$($primaryContract.Title.Name)] with externalId [$disciplineSearchValue]"
    }
    if ($mappedObject.Count -gt 1) {
        throw "Multiple entries found in discipline mapping for title [$($primaryContract.Title.Name)] with externalId [$disciplineSearchValue]: [$($mappedObject.Discipline -join ', ')]"
    }
    $mappedDiscipline = $mappedObject[0].Discipline

    $actionMessage = 'retrieving access token'
    $splatRequestToken = @{
        Uri         = "$($actionContext.Configuration.AuthUrl)/oauth/token"
        Method      = 'POST'
        Body        = @{
            client_id     = $($actionContext.Configuration.ClientID)
            client_secret = $($actionContext.Configuration.ClientSecret)
            scope         = 'scim'
            grant_type    = 'client_credentials'
            audience      = 'gerimedica-ext'
        }
        Verbose     = $false
        ErrorAction = "Stop"
    }
    $responseAccessToken = Invoke-RestMethod @splatRequestToken

    $headers = [System.Collections.Generic.Dictionary[string, string]]::new()
    $headers.Add('Authorization', "Bearer $($responseAccessToken.access_token)")
    $headers.Add('Accept', 'application/json; charset=utf-8')
    $headers.Add('Content-Type', 'application/json')

    $actionMessage = "querying Ysis account where [ysisInitials] = [$($ysisInitials)]"
    Write-Information "Checking if YsisInitials [$ysisInitials] is unique in Ysis (including archived users)"
    $encodedString = [System.Uri]::EscapeDataString($ysisInitials)

    $splatParamsGetUser = @{
        Uri         = "$($actionContext.Configuration.BaseUrl)/gm/api/um/scim/v3/users?filter=urn:ietf:params:scim:schemas:extension:ysis:2.0:User:ysisInitials%20eq%20%22$encodedString%22&includeArchived=true"
        Method      = 'GET'
        Headers     = $headers
        ContentType = 'application/json'
        Verbose     = $false
        ErrorAction = "Stop"
    }
    # The v3 endpoint returns a SCIM ListResponse, the accounts are in Resources
    $responseAccounts = Invoke-RestMethod @splatParamsGetUser
    [array]$existingAccounts = $responseAccounts.Resources

    $actionMessage = "determining if YsisInitials [$ysisInitials] is unique"
    if (($existingAccounts | Measure-Object).Count -eq 0) {
        Write-Information "YsisInitials [$ysisInitials] is unique"
    }
    else {
        $isUnique = $true
        foreach ($existingAccount in $existingAccounts) {
            # The account of the person itself (when an account reference is known) does not make the value non-unique
            if (-not [string]::IsNullOrEmpty($actionContext.References.Account) -and $existingAccount.id -eq $actionContext.References.Account) {
                continue
            }

            $employeeNumber = $actionContext.Data.EmployeeNumber
            $existingEmployeeNumber = $existingAccount.'urn:ietf:params:scim:schemas:extension:enterprise:2.0:User'.employeeNumber
            $existingDiscipline = $existingAccount.'urn:ietf:params:scim:schemas:extension:ysis:2.0:User'.discipline

            if ($existingEmployeeNumber -ne $employeeNumber) {
                Write-Information "YsisInitials [$ysisInitials] is in use by account [$($existingAccount.id)] with employeeNumber [$existingEmployeeNumber]"
                $isUnique = $false
                continue
            }

            # Same employee: only reusable (reboard) when the discipline is equal
            if ($existingDiscipline -ne $mappedDiscipline) {
                $disciplineError = $true
                # The userName must be unique, including archived accounts. It only needs to be changed when it is not already equal to the Ysis initials
                $resolveUserName = if ($existingAccount.userName -ne $ysisInitials) { " and set its userName to [$ysisInitials]" }
                throw "YsisInitials [$ysisInitials] is in use by account [$($existingAccount.id)] of the same employee [$employeeNumber], but with a different discipline (account: [$existingDiscipline], mapping: [$mappedDiscipline]). This account cannot be reused. To resolve: in Ysis, clear the employeeNumber of account [$($existingAccount.id)]$resolveUserName. Then retry the action."
            }

            Write-Information "YsisInitials [$ysisInitials] belongs to account [$($existingAccount.id)] of the same employee [$employeeNumber] with discipline [$existingDiscipline]. The account can be reused (reboard)"
        }

        if (-not $isUnique) {
            $outputContext.NonUniqueFields.Add('YsisInitials')
        }
    }

    $outputContext.Success = $true
}
catch {
    $ex = $PSItem
    $outputContext.Success = $false
    if ($disciplineError) {
        Write-Error $ex.Exception.Message
    }
    else {
        if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
            $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {
            $errorObj = Resolve-YsisError -ErrorObject $ex
            $warningMessage = "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
            $auditMessage = "Error $($actionMessage). Error: $($errorObj.FriendlyMessage)"
        }
        else {
            $warningMessage = "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
            $auditMessage = "Error $($actionMessage). Error: $($ex.Exception.Message)"
        }
        Write-Warning $warningMessage
        Write-Error $auditMessage
    }

}
