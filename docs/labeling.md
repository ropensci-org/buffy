Labeling
========

Several Buffy responders allow labeling. A responder allowing labeling means that if the responder finish successfully its main task, it can add and/or remove labels to the issue if they are specified in the settings file.

## Settings

Responders allowing labeling will accept these keys in their settings:

```eval_rst
:add_labels: an optional Array of labels to add
:remove_labels: an optional Array of labels to remove
:add_labels_unless_labeled: an optional Array of labels; if the issue already has any of them, the responder doesn't add the :add_labels
```

**Example:**
```yaml
...
  responders:
    example_responder:
      add_labels:
        - review-finished
        - recommend publication
      remove_labels:
        - pending-review
...
```
If the example responder is successful the `review-finished` and `recommend publication` labels will be added and the `pending-review` label will be removed from the issue.

To keep a responder from adding a label that belongs to an earlier stage, list the later stages in `add_labels_unless_labeled`:

```yaml
...
  responders:
    assign_editor:
      add_labels:
        - 1/editor-checks
      add_labels_unless_labeled:
        - 2/seeking-reviewer(s)
        - 3/reviewer(s)-assigned
        - 4/review(s)-in-awaiting-changes
        - 5/awaiting-reviewer(s)-response
        - 6/approved
      remove_labels:
        - 0/editorial-team-prep
...
```
Assigning an editor adds `1/editor-checks`, unless the issue already has a label from `2/seeking-reviewer(s)` to `6/approved`. `0/editorial-team-prep` is removed either way.

## Responders listening to Add/Remove actions

Some responders listen to two opposite `add` and `remove` actions (for instance the [add_remove_assignee responder](./responders/add_remove_assignee)). In these cases, the add action will process the labeling normally –adding the specified `:add_labels` and removing the `:remove_labels`– and the remove action will undo that labeling, i.e. removing the `:add_labels` and adding the labels from the `:remove_labels` setting.
