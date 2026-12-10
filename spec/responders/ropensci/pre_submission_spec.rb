require_relative "../../spec_helper.rb"

describe "rOpenSci pre-submission welcome responders" do
  def production_config
    path = File.expand_path("../../../config/settings-production.yml", __dir__)
    yaml = YAML.load(ERB.new(File.read(path)).result)
    Sinatra::IndifferentHash[yaml.fetch("buffy")]
  end

  def welcome_responders
    @welcome_responders ||= ResponderRegistry.new(production_config)
      .responders.grep(WelcomeResponder)
  end

  def queued_service_names
    ExternalServiceWorker.jobs.map { |job| job.fetch("args").first.fetch("name") }
  end

  def dispatch(submission_type, stats: false)
    checkbox = stats ? "- [x] Spatial Analyses" : "- [ ] Spatial Analyses"
    issue_body = <<~BODY
      <!--submission-type-->#{submission_type}<!--end-submission-type-->
      <!--repourl-->https://github.com/U-Shift/GTFShift/tree/ropensci-software-review<!--end-repourl-->
      #{checkbox}
    BODY

    context = OpenStruct.new(event_action: "issues.opened",
                             issue_id: 143,
                             issue_author: "contributor",
                             issue_title: "A package",
                             issue_labels: [],
                             issue_body: issue_body,
                             repo: "ropensci/software-review",
                             sender: "contributor")

    welcome_responders.each do |responder|
      disable_github_calls_for(responder)
      responder.call("", context)
    end
  end

  def responder_named(name)
    welcome_responders.find { |responder| responder.params[:name] == name }
  end

  it "queues pkgmatch and editorcheck for a non-stats pre-submission" do
    dispatch("Pre-submission")
    expect(queued_service_names).to contain_exactly("pkgmatch", "editorcheck")
  end

  it "checks the package for a stats pre-submission" do
    dispatch("Pre-submission", stats: true)

    expect(queued_service_names).to contain_exactly("pkgmatch", "editorcheck")
    expect(responder_named("pre_submission")).to have_received(:label_issue).with(["0/presubmission"])
    expect(responder_named("pre_submission_stats")).to have_received(:label_issue).with(["stats"])
  end
end
