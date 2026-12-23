#!/bin/bash

: "${MAILDIR:?MAILDIR env var is not set}"

## Prefix of the files given by notmuch. Do not normalize it: notmuch does not.
DB_PATH=$(notmuch config get database.path) || exit 1

## Move $1 to the *relative to $MAILDIR* $2 directory.
function moveTo {
    local fromFile="$1" toDirectory toFile
    toDirectory="${2#/}"           ## Remove first slash if exists.
    toDirectory="${toDirectory%/}" ## Remove last trailing slash if exists.
    toDirectory="${MAILDIR}/${toDirectory}/cur"

    toFile="${fromFile##*/}" ## Filename without directory part.
    ## Remove the mbsync UID, wrong in another folder, but keep the flags (":2,FS").
    [[ "$toFile" =~ ^(.*),U=[0-9]+(.*)$ ]] && toFile="${BASH_REMATCH[1]}${BASH_REMATCH[2]}"

    echo "Moving $fromFile to ${toDirectory}/${toFile}"
    mv -f "$fromFile" "${toDirectory}/${toFile}" || exit 1
}

## Move the mails of the mailbox $1 tagged $2 and matching the filter $3 to its folder $4.
function moveToByFilter {
    local mailbox="$1" accountTag="$2" toDir="$1/$4" filter file
    filter="tag:${accountTag} AND path:\"${mailbox}/**\" AND $3"

    echo "notmuch search --output=files $filter"
    echo -n 'Number of impacted mails is '
    notmuch count --exclude=false -- "$filter"
    echo

    while IFS= read -r file; do
        ## Notmuch gives all the files of a mail, even those of the other mailboxes.
        [[ "$file" == "${DB_PATH}/${mailbox}/"* ]] || continue
        ## Already moved by a previous filter, the database is not yet up to date.
        [ -e "$file" ] || continue
        moveTo "$file" "$toDir" || exit 1
    done < <(notmuch search --exclude=false --output=files -- "$filter")
    wait "$!" || exit 1 ## Exit status of notmuch search.
}

## Nothing is erased here: emptying the trash is up to the mail server.
## $1 = mailbox directory relative to $MAILDIR, $2 = account tag set by .notmuch-tagging*.
function trashMails {
    echo 'Moving emails tagged expire and older than 90 days to trash'
    moveToByFilter "$1" "$2" "tag:expire AND (NOT tag:deleted) AND (NOT tag:delete) AND date:..90d AND (NOT folder:\"$1/trash\")" trash

    echo 'Moving emails tagged delete to trash'
    moveToByFilter "$1" "$2" "tag:delete AND (NOT folder:\"$1/trash\")" trash
}

## Move the mails of one mailbox according to the tags set by .notmuch-tagging.
## Same parameters as trashMails.
function processMailbox {
    echo "Processing $1 (tag:$2)..."
    trashMails "$1" "$2"

    ## Skip the mails trashed or marked as spam by another client: they are still tagged archived.
    echo 'Moving archived mails'
    moveToByFilter "$1" "$2" "tag:archived AND (NOT tag:deleted) AND (NOT tag:delete) AND (NOT folder:\"$1/trash\") AND (NOT folder:\"$1/spam\") AND (NOT folder:\"$1/archive\")" archive
}

function synchronizeNotmuch {
    echo "Synchronizing notmuch without hook"
    notmuch new --no-hooks || exit 1
}

# Make sure we have updated paths
synchronizeNotmuch

echo "Moving messages according to notmuch tags"

###{{### Proton mailboxes: move depending on notmuch tags ###
processMailbox 'ivaldi.me' 'ivaldi.me'
processMailbox 'catchall@ivaldi.me' 'ivaldi.me'
processMailbox 'pi@piprim.fr' 'piprim'
processMailbox 'pi@piprime.fr' 'piprim'
processMailbox 'piprim@pm.me' 'piprim'
###}}###

###{{### Moving OVYA.FR mails depending of notmuch tags ###
## The archived mails are not moved: the Gmail folder "All Mail" is not synchronized.
echo 'Processing OVYA.FR...'
trashMails 'ovya.fr' 'ovya.fr'

## Gmail erases the mails of its trash after 30 days. In its IMAP settings, disable
## "Auto-Expunge" and choose "Move the message to the Trash", otherwise a mail
## removed from the inbox stays in "All Mail".

###}}###

# Make sure we have updated paths
synchronizeNotmuch
