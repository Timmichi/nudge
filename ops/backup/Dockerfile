# The database dump job, as a Railway cron service in the production project. See README.md.
# pg_dump reads servers up to its own major version only, so this is the Postgres 17 client, like our CI and local
# databases. backup.sh compares it with the server's major at startup and stops with BACKUP_FAILED step=version if
# the server is newer. PG_MAJOR is a build argument only so the test can build an older client and prove that check.
# Alpine 3.23.8, pinned by digest (multi-arch): postgresql17-client 17.12, age 1.2.1, aws-cli 2.32.7.
FROM alpine:3.23@sha256:469c9ea410b9215eaee7976ba6c0639039b444be8e5d638f7abbada189971eb2
ARG PG_MAJOR=17
RUN apk add --no-cache "postgresql${PG_MAJOR}-client" age aws-cli ca-certificates
COPY backup.sh /usr/local/bin/backup.sh
RUN chmod +x /usr/local/bin/backup.sh
# Runs once and exits: Railway's cron schedule starts it again.
CMD ["/usr/local/bin/backup.sh"]
