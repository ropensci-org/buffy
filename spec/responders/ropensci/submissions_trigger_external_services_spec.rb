require_relative "../../spec_helper.rb"

describe "Submissions trigger external services" do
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

  def queued_service_locals(name)
    ExternalServiceWorker.jobs
      .map { |job| job.fetch("args") }
      .find { |service, _locals| service.fetch("name") == name }
      &.last
  end

  def dispatch(submission_type, labels: [{"name" => "0/presubmission"}], checked_category: nil)
    issue_body = <<~BODY
      <!--submission-type-->#{submission_type}<!--end-submission-type-->
      <!--repourl-->https://github.com/U-Shift/GTFShift/tree/ropensci-software-review<!--end-repourl-->
      #{"- [x] #{checked_category}" if checked_category}
    BODY

    context = OpenStruct.new(event_action: "issues.opened",
                             issue_id: 143,
                             issue_author: "contributor",
                             issue_title: "A package",
                             issue_body: issue_body,
                             issue_labels: labels,
                             repo: "ropensci/software-review",
                             sender: "contributor")

    welcome_responders.each do |responder|
      disable_github_calls_for(responder)
      responder.call("", context)
    end
  end

  it "queues pkgmatch and editorcheck for a pre-submission" do
    dispatch("Pre-submission")
    expect(queued_service_names).to contain_exactly("pkgmatch", "editorcheck")
  end

  it "queues srrcheck for a stats pre-submission" do
    dispatch("Pre-submission", checked_category: "Spatial Analyses")

    expect(queued_service_names).to contain_exactly("pkgmatch", "editorcheck", "srrcheck")
    expect(queued_service_locals("srrcheck")).to include(
      "repo" => "ropensci/software-review",
      "repourl" => "https://github.com/U-Shift/GTFShift/tree/ropensci-software-review",
      "issue_id" => 143
    )
  end

  it "queues srrcheck for a non-English stats pre-submission" do
    dispatch("pre-envio", checked_category: "Análisis Espacial (Spatial Analyses)")
    expect(queued_service_names).to include("srrcheck")
  end

  it "queues pkgmatch and editorcheck for a Portuguese standard submission" do
    dispatch("Padrão", labels: [])
    expect(queued_service_names).to contain_exactly("pkgmatch", "editorcheck")
  end

  it "welcomes a pre-submission with the pause message" do
    dispatch("Pre-submission")
    pre_submission = welcome_responders.find { |responder| responder.params[:name] == "pre_submission" }
    expect(pre_submission).to have_received(:bg_respond)
      .with(a_string_including("Activities are currently paused until January 4th 2027")).once
  end
end
