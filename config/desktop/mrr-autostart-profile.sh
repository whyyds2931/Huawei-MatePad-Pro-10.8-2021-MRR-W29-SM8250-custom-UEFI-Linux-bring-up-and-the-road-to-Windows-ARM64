# Bring-up hook: let a seatless console hand a job to a real seat0 session.
#
# The serial console (ttyGS0) is not a VT, so logind never attaches its session
# to a seat and libseat refuses to hand out DRM master there.  mrr-weston uses
# this hook to run its gate on a spare VT instead.
#
# Inert unless /run/mrr-autostart.sh exists.  The script is renamed before it is
# sourced, so a login that finds a stale file cannot run it twice, and a normal
# login never runs anything.
if [ -f /run/mrr-autostart.sh ] && [ "$(id -u)" = 0 ]; then
    mv /run/mrr-autostart.sh /run/mrr-autostart.ran.sh 2>/dev/null &&
        bash /run/mrr-autostart.ran.sh
fi
