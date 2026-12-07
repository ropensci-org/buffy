ROpenSci :: Update Slack invites
================================

This responder adds missing author and reviewer entries to the Slack invites Airtable log.
It is meant for retrying after the bot reports a failed update.
Entries that already exist for the package are skipped.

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
