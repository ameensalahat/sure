module Zakat
  # The sources the zakat rules cite (config/zakat/sources.yml). A rule's
  # evidence text links to every source it names, in the order it names them.
  module Sources
    PATH = Rails.root.join("config/zakat/sources.yml")

    Source = Data.define(:key, :title, :url)

    def self.data
      @data ||= YAML.safe_load_file(PATH)
    end

    def self.all
      @all ||= data.fetch("sources").to_h do |key, attrs|
        [ key.to_sym, Source.new(key: key.to_sym, title: attrs.fetch("title"), url: attrs["url"]) ]
      end
    end

    def self.find(key) = all.fetch(key.to_sym)

    def self.cited_in(text)
      return [] if text.blank?

      positions = patterns.filter_map do |key, pattern|
        index = text =~ pattern
        [ index, key ] if index
      end
      positions.sort.map { |_, key| find(key) }.uniq
    end

    def self.for_step(step)
      data.fetch("steps").fetch(step.to_s).map { |key| find(key) }
    end

    def self.patterns
      @patterns ||= data.fetch("sources").to_h do |key, attrs|
        citations = attrs.fetch("citations").map { |citation| "#{Regexp.escape(citation)}(?!\\d)" }
        [ key.to_sym, Regexp.new(citations.join("|"), Regexp::IGNORECASE) ]
      end
    end
    private_class_method :patterns
  end
end
