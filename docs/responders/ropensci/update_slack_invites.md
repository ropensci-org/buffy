ROpenSci :: Update Slack invites
================================

This responder adds missing author and reviewer entries to the `slack-invites` table of the Airtable base set by `airtable_base_id`.
The bot's comments call this table the "Slack invites log".
It is meant for retrying after the bot reports a failed update, and for completing older issues.
Entries that already exist for the package with an email are skipped.
Entries that exist without an email get one if it can now be found.

The same update runs automatically when the second or a later reviewer is added with the [reviewers responder](reviewers_due_date).

## How emails are found

For each person, the bot uses the first email it finds:

1. The public email of their GitHub profile.
2. The email in the Airtable reviewers table, for both reviewers and authors.
3. For authors, the email of the package maintainer on [r-universe](https://ropensci-staging.r-universe.dev), if the maintainer's GitHub login matches.
4. For authors, the email of a package author on r-universe whose name is very similar to the GitHub profile name.
   That r-universe name is saved in the `name-for-email-beware` column so it can be checked before sending the invite.

On r-universe, the package is found by the `Package:` field of the DESCRIPTION pasted in the issue, else by the issue title before `:`.

## Comment

The bot comments listing the people with a new email in the table, without pinging them.
It pings the people still without an email, with an email to copy and send to `info@ropensci.org` if they want an invite.
They are pinged again each time the update runs until their entry has an email.
The bot does not know who is already in the rOpenSci Slack workspace, so the comment can also list or ping existing members.
If Airtable fails, the bot pings `@ropensci/admin` and suggests running this command.

## Listens to

```
@botname update slack invites
```

## Settings key

`ropensci_update_slack_invites`

## Example:

Allow the command to be run only by the admin team:

```yaml
...
  responders:
    ropensci_update_slack_invites:
      only: admin
...
```
