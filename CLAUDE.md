# Simplarr — Claude Instructions

## Project Overview

**Simplarr** automates Plex media server setup using Docker Compose. PowerShell and Bash scripts configure services via REST APIs: Plex, Radarr, Sonarr, Prowlarr, qBittorrent, Overseerr.

- **Type**: Docker Compose automation (PowerShell, Bash, YAML)
- **Key Scripts**: `setup.ps1/sh` (interactive config), `configure.ps1/sh` (API automation), `dev-testing/test.ps1` and `dev-testing/test.sh` (integration tests)
- **Deployment**: Unified (one machine) or Split (NAS + Pi/Server)

## Critical Patterns

### 1. API Key Retrieval

Read API keys from the service config files (XML/JSON), not from environment variables: services generate their keys on first run and store them locally, so the file is the only source of truth. Configure scripts:
1. Check once for the config file. If it is missing, wait for the services to be healthy (`Wait-ForService` / `wait_for_service`), then ask the user for the keys
2. Read API key from file (XML: `<ApiKey>`, JSON: `"apiKey"`)
3. If the key can't be read, log a clear error and return `$null` (`configure.ps1`) or status 1 (`configure.sh`)

**Config file locations:**
- Radarr/Sonarr/Prowlarr: `$DOCKER_CONFIG/<service>/config.xml` → `<ApiKey>value</ApiKey>`
- Overseerr: `$DOCKER_CONFIG/overseerr/settings.json` → `"main": {"apiKey": "value"}`

### 2. Service Configuration Order

Execute in this exact order (dependencies):
1. **Radarr** → Configure download client + root folder
2. **Sonarr** → Configure download client + root folder
3. **Prowlarr** → Add indexers, THEN sync to Radarr/Sonarr (needs their API keys)
4. **Overseerr** → Check initialization, get API key, configure services

Configure Prowlarr only after Radarr and Sonarr are ready, because it needs their API keys.

### 3. OAuth Cannot Be Automated

**Overseerr requires manual Plex OAuth sign-in** (one-time, browser-based). Cannot be scripted.

**Flow:**
1. User signs in to Overseerr with Plex account → generates API key in `settings.json`
2. Configure script checks initialization, reads API key, configures services
3. If not initialized, skip gracefully with clear warning:
   ```powershell
   Write-Warning "Overseerr not initialized. Sign in at $OverseerrUrl"
   Write-Warning "After signing in, run this script again"
   ```

### 4. Always Wait for Services

Before configuration, wait for each service's health check (`Wait-ForService` / `wait_for_service`: max 30 attempts, 2-second intervals by default). Each service has its own endpoint (Radarr and Sonarr `/api/v3/system/status`, Prowlarr `/api/v1/system/status`, Overseerr `/api/v1/status`, qBittorrent `/`), and HTTP 200, 401 or 302 all count as up (401 means running but not yet keyed):
```powershell
$response = Invoke-WebRequest -Uri "$Url$Endpoint" -Method Get -UseBasicParsing -TimeoutSec 5
if ($response.StatusCode -in @(200, 401, 302)) { # Service ready }
```

### 5. Authentication Headers Required

Include the `X-Api-Key` header in every API request:
```powershell
# CORRECT
Invoke-RestMethod -Uri "$RadarrUrl/api/v3/indexer" -Headers @{
    "X-Api-Key" = $RadarrApiKey
    "Content-Type" = "application/json"
}
```

### 6. Test Design - Handle Uninitialized Services

Tests check initialization before running:
```powershell
$serviceInitialized = $false
try {
    # Overseerr: `initialized` is on the public settings endpoint, not /api/v1/status
    $status = Invoke-RestMethod -Uri "$OverseerrUrl/api/v1/settings/public" -TimeoutSec 10
    $serviceInitialized = $status.initialized -eq $true
} catch { $serviceInitialized = $false }

if (-not $serviceInitialized) {
    Write-Skip "Service tests (requires manual setup)"
} else {
    # Run tests
}
```

## Build and Validation

### Setup Commands
```powershell
# 1. Interactive setup
.\setup.ps1  # Creates .env, directory structure

# 2. Start containers
docker compose -f docker-compose-unified.yml up -d

# 3. Complete Plex setup (browser)
# - http://localhost:32400/web
# - Sign in, add libraries: Movies → /movies, TV → /tv

# 4. Auto-configure services
.\configure.ps1  # Wires services via REST APIs

# 5. Complete Overseerr (browser)
# - http://localhost:5055
# - Sign in with Plex (OAuth)
# - Run .\configure.ps1 again
```

### Testing Commands
```powershell
.\dev-testing\test.ps1 -Quick     # Syntax validation (30 sec)
.\dev-testing\test.ps1            # Full integration tests (15 min)
.\dev-testing\test.ps1 -Cleanup   # With test cleanup
```
```bash
./dev-testing/test.sh             # Bash suite, phases 1-10 (takes no flags; container phases skip without docker)
```

## Common Issues

**"401 Unauthorized"** → Service not initialized or missing API key in headers
**"Config file not found"** → Service hasn't created config yet (wait longer)
**"Service not ready"** → Check Docker logs: `docker logs <service-name>`
**Prowlarr fails** → Radarr/Sonarr must be configured first

## Development Rules

### PowerShell/Bash Parity
Keep `configure.ps1` and `configure.sh` at feature parity:
- Identical function signatures and behavior
- Same error messages and user feedback
- Test both scripts after any change

### Code Style
**PowerShell:** PascalCase functions (`Get-ArrApiKey`), explicit error handling
**Bash:** snake_case functions (`get_arr_api_key`), always quote variables

### Adding New Service Integration
1. Research: API key location, OAuth requirements?
2. Read its API key from its config file: reuse `Get-ArrApiKey` / `get_arr_api_key` for an *arr service, or add a pair like `Get-OverseerrApiKey` / `get_overseerr_api_key`
3. Add configuration functions with API key parameters
4. Update main execution flow (wait → get key → configure)
5. Write tests (handle uninitialized state)
6. Update both PS1 and SH scripts
7. Document manual steps in `readme.md`

## Directory Structure

```
configure.ps1/sh     # API automation (service wiring)
setup.ps1/sh         # Interactive .env setup
preflight.ps1/sh     # Pre-setup checks
dev-testing/test.ps1 # Integration tests (PowerShell)
dev-testing/test.sh  # Integration tests (Bash)
docker-compose-*.yml # Service definitions (unified/nas/pi)
nginx/*.conf         # Reverse proxy configs
templates/           # Pre-configured service templates
```

## Non-Negotiable Order for Service Integrations
1. Read API keys from config files (NOT env vars)
2. Configure in order: Radarr → Sonarr → Prowlarr → Overseerr
3. Handle OAuth with clear user guidance (cannot automate)
4. Wait for service health checks before API calls
5. Test with uninitialized services (graceful skip)
6. Maintain PowerShell/Bash parity
7. Document manual steps honestly: never call a feature "fully automated" if it needs a manual step

## Commits and Branches

From the landing zone's standards; the sections above stay as they are.

- **Commit style:** conventional commits, `<type>: <description>` with feat, fix, refactor, docs, test, chore, perf or ci (the history already follows it). Say what changed in plain words.
- **Branches:** commit on a working branch and open a pull request; never commit on or push `main`. `main` moves only by a merged pull request, with CI green.
- **No attribution lines:** a commit or pull request carries no AI attribution line or trailer.
- **Nothing personal in the repository:** addresses, hostnames, home paths, account names and keys live in `.env` and the service config files, never in a committed file.
