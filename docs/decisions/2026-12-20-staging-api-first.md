# 2026-12-20: The staging API deploys without waiting for the iOS check

Date: 2026-12-20
Decision: On a merge to `main`, the staging API deploys as soon as the server checks (`guard`, `api`, `api-integration`) pass. Nudge Staging's TestFlight upload, now its own workflow (`testflight-staging.yml`), still waits for both the staging API deploy and the `ios` job. Promote now refuses a commit until its `ios` job has passed, since staging no longer proves that. Rule: `specs/001-skeleton/plan.md`, "`deploy-staging.yml`" and "`promote.yml`". Why: the `ios` job needs one of GitHub's Mac runners, which can sit queued for an hour behind pull request checks; one night main's server checks passed at 23:40 PT and staging still hadn't updated an hour later.
Founder's words: "why is deployign to staging taking so long", then "yes deploy the server without waiting"
