###################################################################
# HelloID-Conn-Prov-Target-Ysis-Permissions-Modules-Permissions
# PowerShell V2
###################################################################

$outputContext.Permissions.Add(
    @{
        DisplayName    = "Module: Behandeldossier"
        Identification = @{
            Reference = "YSIS_CORE"
        }
    }
)

$outputContext.Permissions.Add(
    @{
        DisplayName    = "Module: Financieel voor GRZ, Basis GGZ, ELV en ZPM"
        Identification = @{
            Reference = "YSIS_DBC"
        }
    }
)

$outputContext.Permissions.Add(
    @{
        DisplayName    = "Module: Zorgdossier"
        Identification = @{
            Reference = "ECD_CARE"
        }
    }
)

# ECD_ADMIN is added in version 1.09 of the Ysis SCIM documentation (in which MANAGEMENT is removed)
# The name of this module in Ysis is not documented, change the display name when needed
$outputContext.Permissions.Add(
    @{
        DisplayName    = "Module: ECD Admin"
        Identification = @{
            Reference = "ECD_ADMIN"
        }
    }
)

$outputContext.Permissions.Add(
    @{
        DisplayName    = "Module: Financieel voor eerstelijns paramedische zorg, huisartsenzorg en GZSP"
        Identification = @{
            Reference = "FINANCIAL"
        }
    }
)

$outputContext.Permissions.Add(
    @{
        DisplayName    = "Module: Portaal financiële koppeling"
        Identification = @{
            Reference = "FINANCIAL_EXPORT_PORTAL"
        }
    }
)

$outputContext.Permissions.Add(
    @{
        DisplayName    = "Module: Gebruikersbeheer"
        Identification = @{
            Reference = "USER_MANAGEMENT"
        }
    }
)

# Sort on displayname
$outputContext.Permissions = $outputContext.Permissions | Sort-Object DisplayName
