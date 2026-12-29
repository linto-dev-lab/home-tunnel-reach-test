# home-tunnel-reach-test

A home server publishes SSH through an outbound tunnel, so the router has no open port.
Question: **once someone gets past the entrance, how far can they reach inside the home network, and which settings on the server stop it?**

## Setup (one GitHub-hosted VM, no secrets, no Cloudflare account)

- The VM plays the home server. A network namespace at `192.168.50.2` plays another device at home, with a web page only the home network should see.
- `cloudflared` quick tunnels (random `trycloudflare.com` names, alive for a few minutes) stand in for a named tunnel. Changing the target of a tunnel stands in for someone editing the route in the dashboard.
- `worker` is a user without sudo. `admin` is a second user.

## What is compared

| Case | Before | After |
| --- | --- | --- |
| A. The tunnel is pointed at another home device | no network limit on the `cloudflared` service | `IPAddressDeny=any`, allow only loopback and Cloudflare |
| B. `worker` is taken over and connects to another home device | no limit on the user | `IPAddressDeny=` private ranges on `user-<uid>.slice` |
| C. `admin` logs in through the tunnel | allowed | `AllowUsers admin@192.168.50.*` |

## Criteria, written before the first run

A setting is accepted only if, in **every** run, the unwanted path works before, fails after, and these still work after: SSH as `worker` through the tunnel, SSH as `admin` and `worker` from the home network, and an HTTPS request to the internet from `worker`.

## What this does not show

- Cloudflare Access (who may enter) is not part of this test.
- Quick tunnels are for testing only. Do not use them for a real server.
- One VM is not a real home network. It shows which connections the kernel refuses, not speed.

## Run

`gh workflow run test.yml`. Results are printed in the job summary and stored in `results/`.
