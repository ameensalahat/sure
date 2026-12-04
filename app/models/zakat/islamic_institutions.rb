module Zakat
  # The list of fully Islamic banks in config/zakat/islamic_institutions.yml.
  # Matching is exact: the account's institution domain (equal or a
  # subdomain), then its normalized institution name against names and
  # aliases. An unknown bank is conventional.
  module IslamicInstitutions
    PATH = Rails.root.join("config/zakat/islamic_institutions.yml")

    def self.data
      @data ||= YAML.safe_load_file(PATH, permitted_classes: [ Date ])
    end

    def self.version = data["version"]
    def self.last_reviewed = data["last_reviewed"]
    def self.entries = data["institutions"] || []

    def self.islamic?(account) = match(account).present?

    def self.match(account)
      match_domain(account.institution_domain) || match_name(account.institution_name)
    end

    def self.normalize_name(name)
      name.to_s.unicode_normalize(:nfkc).downcase.gsub(/[^\p{L}\p{N}]+/, " ").strip
    end

    def self.match_domain(domain)
      domain = domain.to_s.downcase.delete_prefix("www.")
      return nil if domain.empty?

      entries.find do |entry|
        Array(entry["domains"]).any? { |candidate| domain == candidate || domain.end_with?(".#{candidate}") }
      end
    end

    def self.match_name(name)
      name = normalize_name(name)
      return nil if name.empty?

      entries.find do |entry|
        [ entry["name"], *Array(entry["aliases"]) ].any? { |candidate| normalize_name(candidate) == name }
      end
    end
    private_class_method :match_domain, :match_name
  end
end
