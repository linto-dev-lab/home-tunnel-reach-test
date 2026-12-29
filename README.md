# home-tunnel-reach-test

A home server publishes SSH through an outbound tunnel, so the router has no open port.
Question: **once someone gets past the entrance, how far can they reach inside the home network, and which settings on the server stop it?**

## Setup (one GitHub-hosted VM, no secrets, no Cloudflare account)

- The VM plays the home server. A network namespace at `192.168.50.2` plays another device at home, with a web page only the home network should see.
- `cloudflared` quick tunnels (random `trycloudflare.com` names, alive for a few minutes) stand in for a named tunnel. Changing the target of a tunnel stands in for someone editing the route in the dashboard.
- `worker` is a user without sudo. `owner` stands in for the administrator.

## What is compared

| Case | Before | After |
| --- | --- | --- |
| A. The tunnel is pointed at another home device | no network limit on the `cloudflared` service | `IPAddressDeny=any`, allow only loopback and Cloudflare |
| B. `worker` is taken over and connects to another home device | no limit on the user | `IPAddressDeny=` private IPv4 ranges and all of IPv6 on `user-<uid>.slice` |
| C. `owner` logs in through the tunnel | allowed | `AllowUsers owner@192.168.50.*` |

## Criteria, written before the first run

A setting is accepted only if, in **every** run, the unwanted path works before, fails after, and these still work after: SSH as `worker` through the tunnel, SSH as `owner` and `worker` from the home network, and an HTTPS request to the internet from `worker`.

The IPv6 row was added after run 52529321596, with the same criteria, and everything was measured again.

Runs 52511387695 and 52528008632 are not used either: account-less tunnel names can take minutes to appear, and an early lookup left a cached "no such name", so checks failed for a reason unrelated to the settings. Now all tunnels start first, and nothing is measured until the zone's own DNS servers know every name. If a name never appears, the machine fails instead of reporting a result.

Run 52510833019 was a trial and is not used: the user name `admin` clashed with a group on the image, one redirect was wrong, and the wait for new tunnel names was too short. The criteria did not change.

A blocked tunnel shows as `000` (no answer within 12 seconds) because the kernel drops the packets silently.

## Result (run 52531370046, 2026-12-29)

All six machines (three x86_64, three arm64) met the criteria.

| Check | Before | After |
| --- | --- | --- |
| A. Tunnel pointed at the other device, opened from the internet | page shown | no answer |
| B. `worker` opens the other device, also from a job left after logout | page shown | refused |
| C. `owner`, SSH through the tunnel | logged in | permission denied |
| B. same, over IPv6 | page shown | refused |
| `worker`, SSH through the tunnel | logged in | logged in |
| `owner` and `worker`, SSH from the home network | logged in | logged in |
| `worker`, HTTPS to the internet | 200 | 200 |

Raw files: [results/52531370046](results/52531370046). The earlier run without the IPv6 row gave the same results: [results/52529321596](results/52529321596).

## What this does not show

- Cloudflare Access (who may enter) is not part of this test.
- Quick tunnels are for testing only. Do not use them for a real server.
- One VM is not a real home network. It shows which connections the kernel refuses, not speed.

## Run

`gh workflow run test.yml`. Results are printed in the job summary and stored in `results/`.
