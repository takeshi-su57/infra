# LuckyPlans infrastructure

Traefik serves `v0.api.luckyplans.xyz` on ports 80 and 443 and forwards requests to the host API at `127.0.0.1:9000`. Start the backend separately from `be/`.

## Start and recover

Keep this checkout at a stable path on the API host. Point the `v0.api.luckyplans.xyz` DNS record at the host and make ports 80 and 443 available. With Docker enabled at boot, run:

```sh
docker compose up -d
docker compose ps
```

Docker restarts the Traefik container at boot unless it was explicitly stopped. Traefik obtains and renews its Let's Encrypt certificate over port 80. The `luckyplans-infra_acme` Docker volume stores certificate and account data across container replacements. Retain and protect that volume.

After reboot, run `docker compose ps` and request `https://v0.api.luckyplans.xyz/graphql`. If the API is still stopped, expect HTTP 502 or 504 with a valid certificate. After starting `be/`, verify GraphQL:

```sh
curl --fail-with-body https://v0.api.luckyplans.xyz/graphql \
  -H 'Content-Type: application/json' \
  --data '{"query":"{ __typename }"}'
```

The k3d cluster this replaced no longer exists on the host, so there is no cluster to roll back to. If Traefik itself fails, `docker compose up -d --force-recreate traefik` rebuilds it; certificates survive in the `acme` volume.

## Server releases

The backend runs from versioned releases under a small launcher. CI builds a release on every merge to `be` main; nothing reaches this host until an admin presses **Upgrade** on Settings › Controls or runs `lpctl upgrade` here. The design and the full runbook are in the backend repository: `be/docs/server-release.md`.

| File | What it is |
|---|---|
| `server/install.sh` | Creates the release home, copies the launcher, writes the systemd user unit and the `lpctl` command. Starts nothing, moves nothing. |
| `server/adopt-data.sh` | One-time rename of `be/.cache` and `be/logs` into the release home, leaving links behind. Dry run unless `--apply`. |
| `server/luckyplans-server.service.template` | The unit `install.sh` fills in. |
| `databases/compose.yaml` | Postgres, Redis and ClickHouse with pinned images, restart after reboot, and host-only ports, on the existing data volumes. |

### Moving the live server (once)

Do this with the owner present; it stops trading for a few minutes.

1. Merge the backend change and wait for CI to publish a release that has `luckyplans-server.tar.gz` (GitHub › `be` › Releases).
2. Create a fine-grained GitHub token with **Contents: read** on the `be` repository only.
3. `server/install.sh`, then put the token in `~/luckyplans-server/server.env` as `SERVER_RELEASE_TOKEN=`.
4. `lpctl list` shows the releases; `lpctl stage <version>` downloads and checks one. Nothing running changes.
5. In Controls, **Pause** the system. Stop the API that was started by hand (Ctrl-C in its terminal).
6. `server/adopt-data.sh` (reads only), then `server/adopt-data.sh --apply`.
7. `lpctl upgrade <version>`: applies any pending migrations and makes that release current.
8. `systemctl --user start luckyplans-server`, then `lpctl status` until it says the release is applied.
9. In Controls, **Resume**. From now on, upgrades are a button.

To undo the move: `systemctl --user disable --now luckyplans-server`, then start the API from `be/` as before. `be/.cache` and `be/logs` are links to the same files, so nothing has to be moved back.

### Databases

The database containers currently have no restart policy, so they stay down after a reboot. This fixes that without recreating anything:

```sh
docker update --restart unless-stopped lucky-plan-be-postgresql-app-1 lucky-plan-be-redis-1 luckyplans-nerve-clickhouse-1
```

Postgres (5434) and Redis (6379) are also published on every network address, and Docker-published ports bypass ufw. `databases/compose.yaml` binds them to this host only. Switching to it recreates the containers on the same volumes, so do it with the server stopped:

```sh
cd databases
cp /path/with/passwords .env   # POSTGRES_PASSWORD, CLICKHOUSE_USER, CLICKHOUSE_PASSWORD
docker stop lucky-plan-be-postgresql-app-1 lucky-plan-be-redis-1 luckyplans-nerve-clickhouse-1
docker compose up -d
docker compose ps
```

The volumes are declared `external`, so compose stops with an error instead of creating an empty database if a volume name is wrong. Remove the old stopped containers only after the server is running again.
