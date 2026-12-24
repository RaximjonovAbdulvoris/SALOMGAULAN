#!/usr/bin/env bash
set -euo pipefail
umask 077
cd /root/SALOMGAULAN
unit=salomgaulan.service
file=bot/handlers/driver.py
exec 9>/run/salom-offer.lock
flock -n 9
systemctl is-active --quiet "$unit"
pid=$(systemctl show "$unit" -p MainPID --value)
test "$(readlink -f "/proc/$pid/cwd")" = "$PWD"
test -f .env
test ! -L "$file"
old=793cb6ef32c18dd551981a9602195f639b807715cc5e0d60e01f09c9d05ae488
new=c3050685b147f098a828598b9465d6aee9e40ac8bd0678b9b4cd44075557ca7e
hash=$(sha256sum "$file" | cut -d' ' -f1)
if [[ $hash == "$new" ]]; then echo 'Oferta kodi allaqachon mavjud'; exit 0; fi
[[ $hash == "$old" ]] || { echo 'Server driver.py versiyasi farq qiladi. Hech narsa almashtirilmadi.'; exit 1; }
store=$(python3 - "$pid" <<'PY'
import sys,os,pathlib
env=dict(x.split(b'=',1) for x in pathlib.Path('/proc',sys.argv[1],'environ').read_bytes().split(b'\0') if b'=' in x)
print(os.path.realpath(os.fsdecode(env.get(b'PERSIST_DIR') or b'.')))
PY
)
for name in bot_persistence.pkl bot_persistence.key application_numbers.sqlite3; do
  [[ -s "$store/$name" && ! -L "$store/$name" ]] || { echo "$name topilmadi. Bot to‘xtatilmadi."; exit 1; }
done
b=$(mktemp -d /root/salom-backup-XXXXXXXX)
echo "Backup: $b"
curl --fail --silent --show-error --location --retry 2 https://raw.githubusercontent.com/RaximjonovAbdulvoris/SALOMGAULAN/2c0db1a3f62bfeb0486afc68fa2cab43eb707d70/bot/handlers/driver.py -o "$b/new.py"
echo "$new  $b/new.py" | sha256sum -c -
python3 -m py_compile "$b/new.py"
cp -a "$file" "$b/driver.py"
cp -L .env "$b/env"
systemctl cat "$unit" > "$b/service.txt"
printf '%s\n' "$store" > "$b/state-path"
tar --exclude='./.venv' --exclude='./venv' --exclude='./.git' --exclude='*.sqlite3*' --exclude='*.pkl' --exclude='*.key' -czf "$b/code.tgz" .
tar -tzf "$b/code.tgz" >/dev/null
changed=0
recover(){
    trap - EXIT
    if [[ $changed == 1 ]]; then
        cp -a "$b/driver.py" "$file.rollback"
        mv -f "$file.rollback" "$file"
    fi
    systemctl restart "$unit"
    echo 'Yangilash yakunlanmadi. Eski kod qayta ishga tushirildi.'
}
echo 'Kod saqlandi. Arizalar zaxiralanmoqda...'
trap recover EXIT
systemctl stop "$unit"
test "$(systemctl show "$unit" -p Result --value)" = success
for name in bot_persistence.pkl bot_persistence.key; do
    cp "$store/$name" "$b/$name"
    cmp "$store/$name" "$b/$name"
done
python3 - "$store" "$b" <<'PY'
import sqlite3,sys,pathlib
source,target=[pathlib.Path(p)/'application_numbers.sqlite3' for p in sys.argv[1:]]
src=sqlite3.connect(source.as_uri()+'?mode=ro',uri=True)
dst=sqlite3.connect(target)
src.backup(dst)
sql='select max(id) from sequence'
if dst.execute('pragma integrity_check').fetchone()[0]!='ok' or src.execute(sql).fetchone()!=dst.execute(sql).fetchone():
    raise SystemExit('Counter backup failed')
print('Counter backup OK')
PY
echo "$old  $file" | sha256sum -c -
install -m 644 "$b/new.py" "$file.next"
changed=1
mv -f "$file.next" "$file"
systemctl start "$unit"
first=$(systemctl show "$unit" -p MainPID --value)
sleep 8
systemctl is-active "$unit"
test "$first" = "$(systemctl show "$unit" -p MainPID --value)"
cmp "$store/bot_persistence.key" "$b/bot_persistence.key"
trap - EXIT
echo "SALOM oferta o‘rnatildi. Backup: $b"
