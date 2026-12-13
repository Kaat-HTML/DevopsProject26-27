FROM restic/restic:0.20.0
RUN apk add --no-cache postgresql16-client sqlite
COPY backup.sh /usr/local/bin/backup.sh
ENTRYPOINT ["/bin/sh", "/usr/local/bin/backup.sh"]
CMD ["backup"]
