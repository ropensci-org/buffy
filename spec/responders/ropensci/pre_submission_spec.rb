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

  def service_job(name)
    ExternalServiceWorker.jobs
      .map { |job| job.fetch("args") }
      .find { |service, _locals| service.fetch("name") == name }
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

  it "checks the package but not srr for a standard pre-submission" do
    dispatch("Pre-submission")
    expect(queued_service_names).to contain_exactly("pkgmatch", "editorcheck")
  end

  it "checks the package and srr for a stats pre-submission" do
    dispatch("Pre-submission", stats: true)

    expect(queued_service_names).to contain_exactly("pkgmatch", "editorcheck", "srrcheck")
    expect(responder_named("pre_submission")).to have_received(:label_issue).with(["0/presubmission"])
    expect(responder_named("pre_submission_stats")).to have_received(:label_issue).with(["stats"])
  end

  it "checks the package for a Spanish pre-submission" do
    dispatch("pre-envio")
    expect(queued_service_names).to contain_exactly("pkgmatch", "editorcheck")
  end

  it "checks the package and srr for a Spanish stats pre-submission" do
    dispatch("pre-envio", stats: true)
    expect(queued_service_names).to contain_exactly("pkgmatch", "editorcheck", "srrcheck")
  end

  it "preserves services for a full Standard submission" do
    dispatch("Standard")
    expect(queued_service_names).to contain_exactly("pkgmatch", "editorcheck")
  end

  it "preserves services for a full Stats submission" do
    dispatch("Stats", stats: true)
    expect(queued_service_names).to contain_exactly("pkgmatch", "editorcheck")
  end

  it "configures the package and srr checks for a stats pre-submission" do
    dispatch("Pre-submission", stats: true)
    repo_url = "https://github.com/U-Shift/GTFShift/tree/ropensci-software-review"

    editorcheck, editorcheck_locals = service_job("editorcheck")
    expect(editorcheck).to include(
      "url" => "https://reviewbot.ropensci.org/editorcheck",
      "method" => "get",
      "data_from_issue" => ["repo", "repourl", "issue_id"],
      "template_file" => "goodpractice.md"
    )
    expect(editorcheck.fetch("query_params")).to have_key("secret")
    expect(editorcheck_locals.fetch("repourl")).to eq(repo_url)
    expect(editorcheck_locals.fetch("repo")).to eq("ropensci/software-review")
    expect(editorcheck_locals.fetch("issue_id")).to eq(143)

    srrcheck, srrcheck_locals = service_job("srrcheck")
    expect(srrcheck).to include(
      "url" => "https://reviewbot.ropensci.org/srrcheck",
      "method" => "get",
      "data_from_issue" => ["repo", "repourl", "issue_id"],
      "silent" => true
    )
    expect(srrcheck.fetch("query_params")).to have_key("secret")
    expect(srrcheck_locals.fetch("repourl")).to eq(repo_url)
    expect(srrcheck_locals.fetch("repo")).to eq("ropensci/software-review")
    expect(srrcheck_locals.fetch("issue_id")).to eq(143)
  end
end
