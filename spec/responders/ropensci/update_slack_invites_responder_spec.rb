require_relative "../../spec_helper.rb"

describe Ropensci::UpdateSlackInvitesResponder do

  subject do
    described_class
  end

  before do
    settings = { env: {bot_github_user: "ropensci-review-bot"} }
    @responder = subject.new(settings, {})
  end

  describe "listening" do
    it "should listen to new comments" do
      expect(@responder.event_action).to eq("issue_comment.created")
    end

    it "should define regex" do
      expect(@responder.event_regex).to match("@ropensci-review-bot update slack invites")
      expect(@responder.event_regex).to match("@ropensci-review-bot update slack invites.  \r\n")
      expect(@responder.event_regex).to_not match("@ropensci-review-bot update slack invites now")
    end
  end

  describe "#process_message" do
    before do
      disable_github_calls_for(@responder)
      @responder.context = OpenStruct.new(issue_id: 33,
                                          issue_title: "Bioinfo package",
                                          issue_author: "author",
                                          repo: "ropensci/testing",
                                          sender: "admin1")
      @msg = "@ropensci-review-bot update slack invites"
    end

    it "should queue the slack-invites job with the reviewers list" do
      issue_body = "...Reviewers: <!--reviewers-list-->@rev1, @rev2<!--end-reviewers-list--> ..."
      allow(@responder).to receive(:issue_body).and_return(issue_body)
      expect(@responder).to receive(:airtable_slack_invites).with(["@rev1", "@rev2"])
      @responder.process_message(@msg)
    end

    it "should queue the slack-invites job without reviewers" do
      issue_body = "...Reviewers: <!--reviewers-list-->TBD<!--end-reviewers-list--> ..."
      allow(@responder).to receive(:issue_body).and_return(issue_body)
      expect(@responder).to receive(:airtable_slack_invites).with([])
      @responder.process_message(@msg)
    end

    it "should respond to github" do
      allow(@responder).to receive(:issue_body).and_return("")
      allow(@responder).to receive(:airtable_slack_invites)
      expect(@responder).to receive(:respond).with("Updating the Slack invites log. I'll comment again if anyone new is added.")
      @responder.process_message(@msg)
    end
  end
end
