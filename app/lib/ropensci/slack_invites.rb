# Queues the slack-invites Airtable job; shared by rOpenSci responders
module Ropensci
  module SlackInvites
    def airtable_slack_invites(all_reviewers)
      all_reviewers = all_reviewers.map {|r| user_login(r)}
      author1 = read_value_from_body("author1")
      author1 = context.issue_author if author1.empty?
      author_others = read_value_from_body("author-others").split(",").map(&:strip) - [""]
      author_others = author_others.map {|a| user_login(a)}
      package_name = read_value_from_body("package-name")
      package_name = context.issue_title if package_name.empty?
      Ropensci::AirtableWorker.perform_async("slack_invites",
                                             serializable(params),
                                             serializable(locals),
                                             { "reviewers" => all_reviewers, "author" => user_login(author1), "author_others" => author_others, "package_name" => package_name, "r_universe_package_name" => r_universe_package_name(package_name) })
    end

    # From the pasted DESCRIPTION, else from a "pkgname: Title" title
    def r_universe_package_name(package_name)
      issue_body[/^Package:[ \t]*([A-Za-z0-9.]+)/, 1] || package_name.split(":").first.to_s.strip
    end

    def list_of_reviewers
      @list_of_reviewers ||= read_value_from_body("reviewers-list").split(",").map(&:strip)-[no_reviewer_text]
    end

    def no_reviewer_text
      params[:no_reviewer_text] || 'TBD'
    end
  end
end
