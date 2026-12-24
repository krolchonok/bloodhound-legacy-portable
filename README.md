# bloodhound-legacy-portable

One-script portable launcher for BloodHound Legacy 4.3.1: Neo4j 4.4 + JRE 17 + GUI, all downloaded into `./bhl` next to the script. No Docker needed in the normal path.

```bash
git clone https://github.com/krolchonok/bloodhound-legacy-portable
cd bloodhound-legacy-portable
./bloodhound-legacy.sh up
```

GUI login: `bolt://127.0.0.1:7687`, user `neo4j`, password `bloodhound`.

First run downloads about 270 MB, later runs are offline. After setup the folder is self-contained: `bhl/run.sh` starts everything and `bhl` can be moved or copied.

Commands: `up`, `gui`, `start`, `stop`, `status`, `setup`, `clean`.
Env: `BHL_NEO4J_PASSWORD`, `BHL_BOLT_PORT`, `BHL_HTTP_PORT`, `BHL_HEAP`.

Requirements: Linux x64, curl, unzip, a graphical session for the GUI. If `dist.neo4j.org` is unreachable, the script extracts Neo4j and its JDK from the `neo4j:4.4` Docker image instead (needs Docker, image is removed afterwards), or you can drop `neo4j-community-*-unix.tar.gz` into `bhl/`.

## Windows (PowerShell 5.1+, x64)

One-liner (downloads the script to `%USERPROFILE%\bhl-portable` and runs it; first run fetches Neo4j, JRE and the GUI; no prompts):

```powershell
$d="$env:USERPROFILE\bhl-portable"; ni $d -ItemType Directory -Force | Out-Null; iwr -UseBasicParsing "https://raw.githubusercontent.com/krolchonok/bloodhound-legacy-portable/main/bloodhound-legacy.ps1?$([guid]::NewGuid())" -OutFile "$d\bloodhound-legacy.ps1"; & "$d\bloodhound-legacy.ps1"
```

GUI login: `bolt://127.0.0.1:7687`, user `neo4j`, password `bloodhound` (change with `-Password` or `$env:BHL_NEO4J_PASSWORD` before the first run; Neo4j needs 8+ characters).

Later runs: `& "$env:USERPROFILE\bhl-portable\bloodhound-legacy.ps1"`. Actions: `up` (default), `setup`, `start`, `gui`, `status`, `console`.

Neo4j 4.4.48 is downloaded from this repo's [release](https://github.com/krolchonok/bloodhound-legacy-portable/releases/tag/neo4j-4.4.48-win) because `dist.neo4j.org` is geo-blocked in some regions. Offline: put `neo4j-community-4.4.48-windows.zip` next to the script or pass `-Neo4jZip` / `-JavaZip`. If scripts are blocked, run once: `Set-ExecutionPolicy -Scope Process Bypass`.
