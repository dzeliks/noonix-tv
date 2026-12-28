# stands in for an lg tv in developer mode: key server on 9991, ssh on 9922, luna-send-pub that answers like the tv
FROM alpine:3.20
RUN apk add --no-cache openssh-server openssh-keygen dropbear busybox-extras openssl && adduser -D -s /bin/sh prisoner && passwd -u prisoner 2>/dev/null; \
 mkdir -p /media/developer/temp /srv/www /var/luna/preferences /home/prisoner/.ssh && \
 ssh-keygen -q -t rsa -b 2048 -m PEM -N A1B2C3 -f /srv/www/webos_rsa && mv /srv/www/webos_rsa.pub /home/prisoner/.ssh/authorized_keys && \
 chown -R prisoner /home/prisoner /media/developer && chmod 700 /home/prisoner/.ssh && chmod 644 /srv/www/webos_rsa && ssh-keygen -A && mkdir -p /etc/dropbear && \
 echo 0123456789abcdef0123456789abcdef > /var/luna/preferences/devmode_enabled
COPY luna-send-pub /usr/bin/luna-send-pub
COPY run /run.sh
RUN chmod 755 /usr/bin/luna-send-pub /run.sh
CMD ["/run.sh"]
