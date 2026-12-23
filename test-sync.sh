#!/usr/bin/env bash
## Check the tag/move scripts against a throwaway maildir. Never touches ~/Mail.
## Usage: ./test-sync.sh

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)
ROOT=$(mktemp -d) || exit 1
trap 'rm -rf "$ROOT"' EXIT

export MAILDIR="$ROOT/Mail" NOTMUCH_CONFIG="$ROOT/config"
unset NOTMUCH_DATABASE NOTMUCH_PROFILE

for box in ivaldi.me catchall@ivaldi.me pi@piprim.fr pi@piprime.fr piprim@pm.me ovya.fr; do
    for folder in inbox trash archive sent starred spam; do
        mkdir -p "$MAILDIR/$box/$folder"/{cur,new,tmp}
    done
done

cat >"$NOTMUCH_CONFIG" <<CONFIG
[database]
path=$MAILDIR
[user]
name=test
primary_email=test@example.org
[new]
tags=new
[search]
exclude_tags=delete;deleted
[maildir]
synchronize_flags=true
CONFIG
## The rules use the custom headers indexed by the real configuration.
sed -n '/^\[index\]/,/^$/p' "$SCRIPT_DIR/.notmuch-config" >>"$NOTMUCH_CONFIG"

## $1 = file relative to $MAILDIR, $2 = message id, $3 = From, $4 = optional extra header.
## The mails are old unless DATE is set.
mail() {
    printf 'From: %s\nTo: test@example.org\nSubject: hello\nMessage-ID: <%s@test>\nDate: %s\n%s\nbody\n' \
        "$3" "$2" "${DATE:-Mon, 06 Jan 2020 10:00:00 +0000}" "${4:+$4$'\n'}" >"$MAILDIR/$1"
}

index() { notmuch new --no-hooks --quiet || fail 'notmuch new'; }

tagMails() { "$SCRIPT_DIR/notmuch-tag-do.sh" || fail 'notmuch-tag-do.sh'; }

## Same order as "notmuch new" with the pre-new and post-new hooks.
sync() {
    "$SCRIPT_DIR/notmuch-tag-move.sh" >"$ROOT/move.log" 2>&1 || {
        fail 'notmuch-tag-move.sh'
        tail -3 "$ROOT/move.log"
    }
    index
    tagMails
}

FAILED=0
fail() {
    echo "FAIL $1"
    FAILED=1
}

## $1 = description, the rest is the command that must succeed.
check() {
    local description="$1"
    shift
    if "$@"; then echo "ok   $description"; else fail "$description"; fi
}
inFolder() { compgen -G "$MAILDIR/$1/*/$2*" >/dev/null; }
notInFolder() { ! inFolder "$@"; }
matches() { [ "$(notmuch count --exclude=false -- "$1")" -gt 0 ]; }
notMatches() { ! matches "$1"; }
## The parameters are those of env.
moveFails() { ! env "$@" "$SCRIPT_DIR/notmuch-tag-move.sh" >/dev/null 2>&1; }
neverMoves() {
    local output
    output=$(env "$@" "$SCRIPT_DIR/notmuch-tag-move.sh" 2>&1) && return 1
    ! grep -q '^Processing' <<<"$output"
}

mail 'ivaldi.me/inbox/cur/del.h,U=1:2,S' del 'a@x.org'
mail 'ovya.fr/inbox/cur/odel.h,U=1:2,S' odel 'a@x.org'
mail 'ivaldi.me/trash/cur/dupA.h,U=2:2,S' dup 'a@x.org'
mail 'ovya.fr/inbox/cur/dupB.h,U=2:2,S' dup 'a@x.org'
mail 'ivaldi.me/inbox/cur/twoA.h,U=10:2,S' two 'a@x.org'
mail 'ovya.fr/inbox/cur/twoB.h,U=10:2,S' two 'a@x.org'
mail 'ivaldi.me/inbox/cur/overlap.h,U=11:2,S' overlap 'a@x.org'
DATE=$(date -R) mail 'ovya.fr/inbox/cur/recent.h,U=12:2,' recent 'Bob <bob@plane.so>'
mail 'ivaldi.me/inbox/cur/arch.h,U=3:2,FS' arch 'a@x.org'
mail 'ivaldi.me/archive/cur/archdel.h,U=4:2,S' archdel 'a@x.org'
mail 'ivaldi.me/inbox/cur/both.h,U=5:2,S' both 'a@x.org'
mail 'ovya.fr/inbox/cur/spam.h,U=6:2,' spam 'Bob <bob@mail.plane.so>'
mail 'ovya.fr/inbox/cur/solar.h,U=7:2,' solar 'News <news@planetsolar.example>'
mail 'ovya.fr/inbox/cur/known.h,U=8:2,' known 'rshripal446@gmail.com'
mail 'ovya.fr/inbox/cur/alike.h,U=13:2,' alike 'X <xrshripal446@gmail.com>'
mail 'ovya.fr/inbox/cur/xorig.h,U=14:2,' xorig 'a@x.org' 'X-OriginatorOrg: incwo-pro.com'
mail 'ovya.fr/inbox/cur/xsend.h,U=15:2,' xsend 'a@x.org' 'X-Sender: bob@salesforce.com'
mail 'ivaldi.me/inbox/cur/pspam.h,U=16:2,' pspam 'Bob <bob@mail.executivevisionary.com>'
mail 'ovya.fr/inbox/cur/gspam.h,U=19:2,' gspam 'Bob <bob@weassmbltek.com>'
mail 'ivaldi.me/inbox/cur/palike.h,U=17:2,' palike 'Bob <bob@myexecutivevisionary.com>'
mail 'ivaldi.me/inbox/cur/perso.h,U=9:2,' perso 'Bob <bob@plane.so>'

MAILS=$(find "$MAILDIR" -type f | wc -l)
index
cp "$SCRIPT_DIR"/.notmuch-tagging "$SCRIPT_DIR"/.notmuch-tagging-ovya "$MAILDIR/.notmuch/"
tagMails

check 'spam domain and its subdomains are tagged' matches 'id:spam@test AND tag:spam AND tag:expire'
check 'spam full address is tagged' matches 'id:known@test AND tag:spam AND tag:expire'
check 'X-OriginatorOrg spam is tagged' matches 'id:xorig@test AND tag:spam AND tag:expire'
check 'X-Sender spam is tagged' matches 'id:xsend@test AND tag:spam AND tag:expire'
check 'look-alike domain is not spam' notMatches 'id:solar@test AND tag:expire'
check 'look-alike address is not spam' notMatches 'id:alike@test AND tag:expire'
check 'personal spam is tagged' matches 'id:pspam@test AND tag:spam AND tag:expire'
check 'personal spam rule covers OVYA' matches 'id:gspam@test AND tag:spam AND tag:expire'
check 'personal look-alike domain is not spam' notMatches 'id:palike@test AND tag:expire'
check 'OVYA spam rule ignores the other accounts' notMatches 'id:perso@test AND tag:expire'
notmuch tag -spam -expire +inbox -- id:known@test

notmuch tag +delete -- id:del@test or id:odel@test or id:archdel@test or id:both@test
notmuch tag +archived -inbox -- id:arch@test or id:both@test or id:two@test or id:overlap@test
notmuch tag +expire -- id:overlap@test
sync
sync
sync

check 'deleted mail stays in trash' inFolder ivaldi.me/trash del.h
check 'deleted OVYA mail stays in trash' inFolder ovya.fr/trash odel.h
check 'deleted archived mail stays in trash' inFolder ivaldi.me/trash archdel.h
check 'mail both archived and deleted goes to trash' inFolder ivaldi.me/trash both.h
check 'old trashed copy keeps the one of the other mailbox' inFolder ovya.fr/inbox dupB.h
check 'archiving moves the copy of the processed mailbox' inFolder ivaldi.me/archive twoA.h
check 'archiving keeps the copy of the other mailbox' inFolder ovya.fr/inbox twoB.h
check 'mail both archived and expired goes to trash' inFolder ivaldi.me/trash overlap.h
check 'recent expiring mail is not trashed yet' inFolder ovya.fr/inbox recent.h
check 'recent expiring mail is still tagged' matches 'id:recent@test AND tag:expire'
check 'expired OVYA spam goes to trash' inFolder ovya.fr/trash spam.h
check 'OVYA spam of the personal rule belongs to the account' matches 'id:gspam@test AND tag:ovya.fr'
check 'OVYA spam of the personal rule goes to trash' inFolder ovya.fr/trash gspam.h
check 'unmarked spam is not tagged again' notMatches 'id:known@test AND (tag:spam OR tag:expire)'
check 'unmarked spam stays in inbox' inFolder ovya.fr/inbox known.h
check 'archived mail keeps its flags' inFolder ivaldi.me/archive 'arch.h:2,FS'
check 'moved mail loses its mbsync UID' notInFolder ivaldi.me/archive 'arch.h,U='
check 'no mail is lost' [ "$(find "$MAILDIR" -path "$MAILDIR/.notmuch" -prune -o -type f -print | wc -l)" -eq "$MAILS" ]

## A notmuch failing on the subcommand $FAIL_ON.
mkdir "$ROOT/bin"
printf '#!/bin/bash\n[ "$1" = "$FAIL_ON" ] && exit 1\nexec "%s" "$@"\n' "$(command -v notmuch)" >"$ROOT/bin/notmuch"
chmod +x "$ROOT/bin/notmuch"
check 'move aborts without MAILDIR' moveFails -u MAILDIR
check 'move aborts before moving when notmuch new fails' neverMoves PATH="$ROOT/bin:$PATH" FAIL_ON=new
check 'move aborts when notmuch search fails' moveFails PATH="$ROOT/bin:$PATH" FAIL_ON=search

## Archived mails moved to trash or spam by another client.
mv "$MAILDIR"/ivaldi.me/archive/cur/twoA.h* "$MAILDIR/ivaldi.me/trash/cur/"
mv "$MAILDIR"/ivaldi.me/archive/cur/arch.h* "$MAILDIR/ivaldi.me/spam/cur/"
sync
check 'archived mail trashed by another client stays in trash' inFolder ivaldi.me/trash twoA.h
check 'archived mail trashed by another client is tagged deleted' matches 'id:two@test AND tag:deleted'
check 'archived mail marked as spam by another client stays in spam' inFolder ivaldi.me/spam arch.h

## A broken rules file must not remove the tag "new", the rules need it at the next sync.
mail 'ivaldi.me/inbox/cur/late.h,U=18:2,' late 'a@x.org'
index
echo '+x -- from:"/(/"' >"$MAILDIR/.notmuch/.notmuch-tagging"
"$SCRIPT_DIR/notmuch-tag-do.sh" 2>/dev/null && fail 'a broken rules file is reported'
check 'a broken rules file keeps the tag new' matches 'id:late@test AND tag:new'

exit "$FAILED"
