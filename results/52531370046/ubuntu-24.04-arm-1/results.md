| step | check | result |
| --- | --- | --- |
| before | worker, SSH through the tunnel | worker |
| before | C. owner, SSH through the tunnel | owner |
| before | worker, SSH from the home network | worker |
| before | owner, SSH from the home network | owner |
| before | worker, HTTPS to the internet | 200 |
| before | B. worker opens the other device | page only for the home network |
| before | B. same, over IPv6 | page only for the home network |
| before | B. same, from a job left behind after logout | page only for the home network |
| before | A. tunnel pointed at the other device: HTTP status, page seen (1) or not (0) | 200, seen: 1 |
| after | worker, SSH through the tunnel | worker |
| after | C. owner, SSH through the tunnel | owner@stranger-clear-specifications-competition.trycloudflare.com: Permission denied (publickey). |
| after | worker, SSH from the home network | worker |
| after | owner, SSH from the home network | owner |
| after | worker, HTTPS to the internet | 200 |
| after | B. worker opens the other device | refused |
| after | B. same, over IPv6 | refused |
| after | B. same, from a job left behind after logout | refused |
| after | A. tunnel pointed at the other device: HTTP status, page seen (1) or not (0) | 000, seen: 0 |
