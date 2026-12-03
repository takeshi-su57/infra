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

## Server and databases

The server's install script, its release launcher and the database compose file live in the backend repository: `be/scripts/server/install.sh`, `be/docker-compose.yml`, runbook `be/docs/server-release.md`. This repository only runs Traefik.
