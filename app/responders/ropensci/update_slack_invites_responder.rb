require_relative '../../lib/responder'
require_relative '../../lib/ropensci/slack_invites'

module Ropensci
  class UpdateSlackInvitesResponder < Responder

    include Ropensci::SlackInvites

    keyname :ropensci_update_slack_invites

    def define_listening
      @event_action = "issue_comment.created"
      @event_regex = /\A@#{bot_name} update slack invites\.?\s*\z/i
    end

    def process_message(message)
      airtable_slack_invites(list_of_reviewers)
      respond("Updating the Slack invites log. I'll comment again if anyone new is added.")
    end

    def default_description
      "Add missing author and reviewer entries to the Slack invites log"
    end

    def default_example_invocation
      "@#{bot_name} update slack invites"
    end
  end
end
