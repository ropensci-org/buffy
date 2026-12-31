require_relative "../../spec_helper.rb"

describe "Assigning an editor keeps the review stage" do
  # Uses an empty ENV, so failing tests can't expose secrets.
  def production_config
    stub_const("ENV", {})
    path = File.expand_path("../../../config/settings-production.yml", __dir__)
    yaml = YAML.load(ERB.new(File.read(path)).result)
    Sinatra::IndifferentHash[yaml.fetch("buffy")]
  end

  # Collects the labels the command adds and removes, so the tests can check them.
  def assign_editor(labels:)
    responder = ResponderRegistry.new(production_config)
      .responders.grep(AssignEditorResponder).first
    disable_github_calls_for(responder)
    allow(responder).to receive(:issue_labels).and_return(labels)
    allow(responder).to receive(:label_issue) { |added| @added << added }
    allow(responder).to receive(:unlabel_issue) { |removed| @removed << removed }
    allow(responder).to receive(:update_issue) { |fields| @body = fields[:body] }
    responder.context = OpenStruct.new(
      issue_body: "Editor: <!--editor-->TBD<!--end-editor-->",
      sender: "editor"
    )
    responder.match_data = responder.event_regex.match("@#{responder.bot_name} assign @new-editor as editor")
    responder.process_message("")
  end

  before do
    @added = []
    @removed = []
  end

  it "doesn't add 1/editor-checks to a submission seeking reviewers" do
    assign_editor(labels: ["2/seeking-reviewer(s)"])

    expect(@body).to include("@new-editor")
    expect(@added).to be_empty
  end

  it "moves a submission from 0/editorial-team-prep to 1/editor-checks" do
    assign_editor(labels: ["0/editorial-team-prep"])

    expect(@added).to eq([["1/editor-checks"]])
    expect(@removed).to eq(["0/editorial-team-prep"])
  end
end
