# The database dump job, as a Railway cron service in the production project. See README.md.
# pg_dump reads servers up to its own major version only, so this is the Postgres 17 client, like our CI and local
# databases. backup.sh compares it with the server's major at startup and stops with BACKUP_FAILED step=version if
# the server is newer. PG_MAJOR is a build argument only so the test can build an older client and prove that check.
# Alpine 3.23.8 is pinned by digest (multi-arch), and each tool by its exact package version, so a rebuild can't
# quietly change them. When Alpine drops one of these versions the build fails: bump it here on purpose.
FROM alpine:3.23@sha256:469c9ea410b9215eaee7976ba6c0639039b444be8e5d638f7abbada189971eb2
ARG PG_MAJOR=17
ARG PG_CLIENT_VERSION=17.12-r0
RUN apk add --no-cache "postgresql${PG_MAJOR}-client=${PG_CLIENT_VERSION}" age=1.2.1-r15 aws-cli=2.32.7-r0 ca-certificates
COPY backup.sh /usr/local/bin/backup.sh
RUN chmod +x /usr/local/bin/backup.sh
# Runs once and exits: Railway's cron schedule starts it again.
CMD ["/usr/local/bin/backup.sh"]
