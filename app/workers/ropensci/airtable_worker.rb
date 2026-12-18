require "airrecord"
require "date"
require "did_you_mean"
require "faraday/retry"

# Retries Airtable requests; Airtable blocks for 30s after a 429
module AirrecordRetries
  AIRTABLE_RETRY_OPTIONS = {
    max: 3, interval: 2, backoff_factor: 4,
    retry_statuses: [429, 500, 502, 503, 504],
    methods: Faraday::Retry::Middleware::IDEMPOTENT_METHODS + [:patch],
    exceptions: Faraday::Retry::Middleware::DEFAULT_EXCEPTIONS + [Faraday::ConnectionFailed],
    # POSTs: only reads, rejected requests and failed connections are safe to resend
    retry_if: ->(env, exception) {
      env.url.path.end_with?("/listRecords") || env.status == 429 || exception.is_a?(Faraday::ConnectionFailed)
    }
  }

  def connection
    @connection ||= super.tap { |conn| conn.builder.insert(0, Faraday::Retry::Middleware, AIRTABLE_RETRY_OPTIONS) }
  end
end
Airrecord::Client.prepend(AirrecordRetries)

module Ropensci
  class AirtableWorker < BuffyWorker

    attr_accessor :params, :airtable_config

    R_UNIVERSE_PACKAGES_API_URL = "https://ropensci-staging.r-universe.dev/api/packages"
    R_UNIVERSE_TIMEOUT_SECONDS = 10
    MIN_NAME_SIMILARITY_FOR_EMAIL = 0.9

    def perform(action, config, locals, params)
      load_context_and_env(locals)
      @params = OpenStruct.new(params)
      @airtable_config = { api_key: buffy_settings["env"]["airtable_api_key"],
                           base_id: buffy_settings["env"]["airtable_base_id"] }
      case action.to_sym
      when :assign_reviewer
        assign_reviewer
      when :remove_reviewer
        remove_reviewer
      when :submit_review
        submit_review(config)
      when :submit_author_response
        submit_author_response
      when :slack_invites
        slack_invites
      when :clear_assignments
        clear_assignments
      when :package_and_authors
        package_and_authors
      end
    end

    def assign_reviewer
      reviewer = user_login(params.reviewer.to_s)
      gh_user = get_user(reviewer)
      if gh_user.nil?
        respond("I could not find user @#{reviewer}") and return
      end

      if gh_user
        # Check if reviewer present in Airtable reviewers-prod or create it
        reviewer_entry = airtable_revs.all(filter: "{github} = '#{gh_user.login}'").first ||
                            airtable_revs.create(github: gh_user.login, name: gh_user.name, email: gh_user.email)

        # Add current_assignment to reviewers
        reviewer_entry["current_assignment"] = issue_url
        reviewer_entry.save

        # Add entry in the **reviews** airtable
        airtable_reviews.create(id_no: "#{context.issue_id}",
                       github: [reviewer_entry.id],
                       onboarding_url: reviewer_entry["current_assignment"],
                       package: params.package_name)

        # Respond to GH with:
        respond("@#{gh_user.login}: If you haven't done so, please fill [this form](https://airtable.com/shrnfDI2S9uuyxtDw) for us to update our reviewers records.")
      end
    end

    def remove_reviewer
      reviewer = user_login(params.reviewer.to_s)

      # Delete current assignment
      reviewer_entry = airtable_revs.all(filter: "{github} = '#{reviewer}'").first
      if reviewer_entry
        reviewer_entry["current_assignment"] = ""
        reviewer_entry.save
      end

      # Delete review entry
      review_entry = airtable_reviews.all(filter: "AND({github} = '#{reviewer}', {id_no} = '#{context.issue_id}')").first
      if review_entry
        review_entry.destroy
      end
    end

    def submit_review(config)
      reviewer = user_login(params.reviewer.to_s)
      review_entry = airtable_reviews.all(filter: "AND({github} = '#{reviewer}', {id_no} = '#{context.issue_id}')").first
      if review_entry
        package_entry = airtable_packages.all(filter: "{package-name} = '#{escaped_package_name}'").first

        review_entry["review_url"] = params.review_url
        review_entry["review_hours"] = params.review_time
        review_entry["review_date"] = Date.parse(params.review_date).strftime("%Y-%m-%d")
        review_entry["packages"] = [package_entry.id] if package_entry
        review_entry.save

        respond("Logged review for _#{reviewer}_ (hours: #{params.review_time})")

        reviewers = params.reviewers.to_s.split(",").map{|r| user_login(r.strip)}

        add_labels = config["label_when_all_reviews_in"]
        add_labels = [add_labels] unless add_labels.is_a?(Array)
        add_labels = add_labels.uniq.compact

        remove_labels = config["unlabel_when_all_reviews_in"]
        remove_labels = [remove_labels] unless remove_labels.is_a?(Array)
        remove_labels = remove_labels.uniq.compact

        unless reviewers.empty? || [add_labels, remove_labels].flatten.empty?
          reviewers_filter = reviewers.inject([]){|_,r| _ << "{github} = '#{r}'"}
          reviewers_condition = reviewers_filter.join(", ")
          filter = "AND(OR(#{reviewers_condition}), {id_no} = '#{context.issue_id}')"
          current_reviews = airtable_reviews.all(filter: filter)
          finished_reviews_count = current_reviews.count {|r| r["review_url"].to_s.strip != ""}

          if finished_reviews_count == reviewers.size
            label_issue(add_labels) unless add_labels.empty?

            set_reminder_for_authors_response(params.package_authors) unless params.package_authors.empty?

            unless remove_labels.empty?
              remove_labels.each {|label| unlabel_issue(label)}
            end
          end
        end
      else
        respond("Couldn't find entry for _#{reviewer}_ in the reviews log")
      end
    end

    def submit_author_response
      package_entry = airtable_packages.all(filter: "{package-name} = '#{escaped_package_name}'").first
      if package_entry
        airtable_author_responses.create(id_no: params.author_response_id,
                                         response_date: params.submitting_date,
                                         package: [package_entry.id],
                                         response_url: params.author_response_url)

        respond("Logged author response!")
      else
        respond("Couldn't find entry for _#{params.package_name}_ in the packages log")
      end
    end

    def slack_invites
      author = get_user(params.author)

      reviewers = []
      params.reviewers.each do |reviewer|
        reviewers << get_user(reviewer)
      end

      author_others = []
      params.author_others.each do |other|
        author_others << get_user(other)
      end

      people_and_roles = [[author, "author1"]] +
                         reviewers.uniq.map { |reviewer| [reviewer, "reviewer"] } +
                         author_others.uniq.map { |other| [other, "author-others"] }
      # Kept outside the loop so invites saved before a failure are still announced
      invites_to_announce = []
      airtable_failed = false
      begin
        people_and_roles.each do |gh_user, role|
          # gh_user is nil if GitHub can't find the login
          invite_to_announce = gh_user && create_or_complete_slack_invite(gh_user, role)
          invites_to_announce << invite_to_announce if invite_to_announce
        end
      rescue Airrecord::Error, Faraday::Error => e
        logger.warn("slack-invites update failed for #{params.package_name}: #{e.message}")
        airtable_failed = true
      end
      return if invites_to_announce.empty? && !airtable_failed

      invited_with_email, invited_without_email = invites_to_announce.partition { |_gh_user, email| email }
      names_with_email = invited_with_email.map { |gh_user, _email| name_and_login_without_mention(gh_user) }.join(", ")
      mentions_without_email = invited_without_email.map { |gh_user, _email| "@#{gh_user.login}" }.join(" ")
      github_identities_without_email = invited_without_email.map { |gh_user, _email| name_and_login_for_email(gh_user) }
      respond_template "slack_invites.md",
                       invited_names_with_email: names_with_email,
                       mentions_without_email: mentions_without_email,
                       github_identities_without_email: github_identities_without_email,
                       airtable_failed: airtable_failed,
                       bot_name: context.bot_name,
                       issue_url: issue_url
    end

    def clear_assignments
      params.reviewers.each do |reviewer|
        reviewer = user_login(reviewer.to_s)

        # Delete current assignment
        reviewer_entry = airtable_revs.all(filter: "{github} = '#{reviewer}'").first
        if reviewer_entry
          reviewer_entry["current_assignment"] = ""
          reviewer_entry.save
        end
      end
    end

    def package_and_authors
      author1_entry = airtable_authors.all(filter: "{github} = '#{params.author1}'").first ||
                      airtable_authors.create(github: params.author1)

      author_others_entries = []
      params.author_others.each do |author_other|

        author_others_entries << (airtable_authors.all(filter: "{github} = '#{author_other}'").first ||
                                 airtable_authors.create(github: author_other))
      end

      package_entry = airtable_packages.all(filter: "{package-name} = '#{escaped_package_name}'").first
      unless package_entry
        airtable_packages.create("package-name" => params.package_name,
                                 "submission-url" => params.submission_url,
                                 "repo-url" => params.repo_url,
                                 "submission-date" => Date.parse(params.submitted_at).strftime("%Y-%m-%d"),
                                 "editor" => params.editor,
                                 "author1" => [author1_entry.id],
                                 "author-others" => author_others_entries.map(&:id))
      end
    end

    private

    def airtable_revs
      @airtable_reviewers_table ||= Airrecord.table(airtable_config[:api_key], airtable_config[:base_id], "reviewers-prod")
    end

    def airtable_reviews
      @airtable_reviews_table ||= Airrecord.table(airtable_config[:api_key], airtable_config[:base_id], "reviews")
    end

    def airtable_slack_invites
      @airtable_slack_invites_table ||= Airrecord.table(airtable_config[:api_key], airtable_config[:base_id], "slack-invites")
    end

    def airtable_authors
      @airtable_authors_table ||= Airrecord.table(airtable_config[:api_key], airtable_config[:base_id], "authors")
    end

    def airtable_packages
      @airtable_packages_table ||= Airrecord.table(airtable_config[:api_key], airtable_config[:base_id], "packages")
    end

    def airtable_author_responses
      @airtable_author_responses_table ||= Airrecord.table(airtable_config[:api_key], airtable_config[:base_id], "author-responses")
    end

    # Returns [gh_user, email] unless the row already had an email
    def create_or_complete_slack_invite(gh_user, role)
      github_url = "https://github.com/#{gh_user.login}"
      existing_invite = airtable_slack_invites.all(filter: "AND({package} = '#{escaped_package_name}', LOWER({github}) = '#{github_url.downcase}')").first
      return nil if existing_invite && !blank_text?(existing_invite["email"])

      email, matched_name = email_and_matched_name(gh_user, role)
      if existing_invite
        if email
          existing_invite["email"] = email
          existing_invite["name-for-email-beware"] = matched_name if matched_name
          existing_invite.save
        end
      else
        invite_fields = { package: params.package_name,
                          name: name_or_github_login(gh_user),
                          email: email,
                          github: github_url,
                          date: Time.now.strftime("%Y-%m-%d"),
                          role: role }
        invite_fields["name-for-email-beware"] = matched_name if matched_name
        airtable_slack_invites.create(invite_fields)
      end
      [gh_user, email]
    end

    # Returns [email, matched_name]; email is nil if not found
    def email_and_matched_name(gh_user, role)
      return [gh_user.email, nil] unless blank_text?(gh_user.email)

      reviewers_table_email = email_from_airtable_reviewers(gh_user.login)
      return [reviewers_table_email, nil] unless blank_text?(reviewers_table_email)
      # Reviewers are not package authors
      return [nil, nil] if role == "reviewer"

      email, matched_name = email_and_matched_name_from_r_universe(gh_user)
      blank_text?(email) ? [nil, nil] : [email, matched_name]
    end

    def email_from_airtable_reviewers(login)
      reviewer_entry = airtable_revs.all(filter: "LOWER({github}) = '#{login.downcase}'").first
      reviewer_entry && reviewer_entry["email"]
    end

    # Returns [email, matched_name]; matched_name is nil unless matched by name
    def email_and_matched_name_from_r_universe(gh_user)
      package_metadata = r_universe_package_metadata
      return [nil, nil] unless package_metadata

      maintainer = package_metadata["_maintainer"] || {}
      if maintainer["login"].to_s.casecmp?(gh_user.login.to_s) && !blank_text?(maintainer["email"])
        return [maintainer["email"], nil]
      end
      return [nil, nil] if blank_text?(gh_user.name)

      normalized_github_name = normalize_person_name(gh_user.name)
      people_with_email = (Array(package_metadata["_authors"]) + [maintainer]).reject do |person|
        blank_text?(person["email"]) || blank_text?(person["name"])
      end
      people_and_similarities = people_with_email.map do |person|
        [person, DidYouMean::JaroWinkler.distance(normalized_github_name, normalize_person_name(person["name"]))]
      end
      closest_person, closest_similarity = people_and_similarities.max_by { |_person, similarity| similarity }
      return [nil, nil] unless closest_person && closest_similarity >= MIN_NAME_SIMILARITY_FOR_EMAIL

      [closest_person["email"], closest_person["name"]]
    end

    def r_universe_package_metadata
      return @r_universe_package_metadata if defined?(@r_universe_package_metadata)

      url = "#{R_UNIVERSE_PACKAGES_API_URL}/#{URI.encode_www_form_component(params.r_universe_package_name)}"
      @r_universe_package_metadata = begin
        r_universe_connection = Faraday.new(request: { timeout: R_UNIVERSE_TIMEOUT_SECONDS }) do |connection|
          connection.request :retry, max: 3, interval: 1, backoff_factor: 2,
                                     retry_statuses: [429, 500, 502, 503, 504],
                                     exceptions: Faraday::Retry::Middleware::DEFAULT_EXCEPTIONS + [Faraday::ConnectionFailed]
        end
        response = r_universe_connection.get(url)
        if response.success?
          JSON.parse(response.body)
        else
          logger.warn("r-universe returned #{response.status} for #{url}")
          nil
        end
      rescue Faraday::Error, JSON::ParserError => e
        logger.warn("r-universe request failed for #{url}: #{e.message}")
        nil
      end
    end

    # Lowercase, no accents or punctuation, sorted words
    def normalize_person_name(name)
      name.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").downcase.gsub(/[^a-z0-9\s]/, " ").split.sort.join(" ")
    end

    def name_and_login_without_mention(gh_user)
      blank_text?(gh_user.name) ? gh_user.login : "#{gh_user.name} (#{gh_user.login})"
    end

    def name_and_login_for_email(gh_user)
      blank_text?(gh_user.name) ? gh_user.login : "#{gh_user.name}, #{gh_user.login}"
    end

    def blank_text?(value) = value.to_s.strip.empty?

    # For Airtable formula strings, which use backslash escapes
    def escaped_package_name
      params.package_name.to_s.gsub("\\") { "\\\\" }.gsub("'") { "\\'" }
    end

    def name_or_github_login(gh_user)
      if gh_user.name.nil? || gh_user.name.empty?
        return "#{gh_user.login} (GitHub username)"
      else
        return gh_user.name
      end
    end

    def set_reminder_for_authors_response(author_list)
      schedule_at = Time.now + (12 * 86400) # 12 days from now
      reminder_txt = "#{author_list.join(', ')}: please post your response with `@ropensci-review-bot submit response <url to issue comment>` if you haven't done so already (this is an automatic reminder).\n\nHere's the author guide for response. https://devguide.ropensci.org/authors-guide.html"

      reminder_locals = {"issue_id" => context.issue_id, "repo" => context.repo}

      AsyncMessageWorker.perform_at(schedule_at, reminder_locals, reminder_txt)
     end
  end
end
