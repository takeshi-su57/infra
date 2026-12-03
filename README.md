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

## Moved to the backend repository

Traefik, the databases and the server's install script now live in the backend repository: `be/docker-compose.yml`, `be/docker/traefik/`, `be/scripts/server/install.sh`, runbook `be/docs/server-release.md`.

The Traefik container on the host still runs from this checkout until it is replaced (runbook, "Containers"). Until then, keep this folder and its `traefik/` files exactly where they are: the running container reads its route from them. After the switch this repository can be archived.
