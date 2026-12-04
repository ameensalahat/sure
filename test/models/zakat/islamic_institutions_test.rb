require "test_helper"

class Zakat::IslamicInstitutionsTest < ActiveSupport::TestCase
  ENTRY = {
    "name" => "Example Islamic Bank", "aliases" => [ "Example Islamic", "البنك الإسلامي المثال" ],
    "domains" => [ "example-islamic.test" ], "country" => "PS", "sources" => [ "https://example-islamic.test/about" ]
  }.freeze

  test "the list file is valid" do
    data = YAML.safe_load_file(Zakat::IslamicInstitutions::PATH, permitted_classes: [ Date ])

    assert_kind_of Integer, data["version"]
    assert_kind_of Date, data["last_reviewed"]
    assert_kind_of Array, data["institutions"]

    domains = []
    names = []
    data["institutions"].each do |entry|
      assert entry["name"].present?, entry.inspect
      assert entry["country"].present?, entry.inspect
      assert Array(entry["sources"]).any?, "#{entry['name']} needs a source"
      Array(entry["sources"]).each { |url| assert_match %r{\Ahttps?://}, url }
      Array(entry["domains"]).each do |domain|
        assert_equal domain.downcase, domain
        assert_not domain.start_with?("www."), domain
        domains << domain
      end
      names.concat([ entry["name"], *Array(entry["aliases"]) ].map { |name| Zakat::IslamicInstitutions.normalize_name(name) })
    end

    assert_equal domains.uniq, domains, "domains must be unique"
    assert_equal names.uniq, names, "names and aliases must be unique"
  end

  test "an unknown bank is conventional" do
    assert_not Zakat::IslamicInstitutions.islamic?(Account.new(institution_name: "Some Bank", institution_domain: "somebank.test"))
    assert_not Zakat::IslamicInstitutions.islamic?(Account.new)
  end

  test "matches the domain exactly or as a subdomain" do
    with_entry do
      assert_equal ENTRY, match(institution_domain: "example-islamic.test")
      assert_equal ENTRY, match(institution_domain: "https://www.online.example-islamic.test/login")
      assert_nil match(institution_domain: "notexample-islamic.test")
      assert_nil match(institution_domain: "example-islamic.test.evil.test")
    end
  end

  test "matches the normalized name or an alias exactly" do
    with_entry do
      assert_equal ENTRY, match(institution_name: "  EXAMPLE islamic-bank ")
      assert_equal ENTRY, match(institution_name: "Example Islamic")
      assert_equal ENTRY, match(institution_name: "البنك الإسلامي المثال")
      assert_nil match(institution_name: "Example Islamic Window of Big Bank")
      assert_nil match(institution_name: "Example")
    end
  end

  test "the domain is tried before the name" do
    with_entry do
      assert_equal ENTRY, match(institution_domain: "example-islamic.test", institution_name: "Unrelated")
    end
  end

  private
    def with_entry
      Zakat::IslamicInstitutions.stubs(:entries).returns([ ENTRY ])
      yield
    end

    def match(**attrs)
      Zakat::IslamicInstitutions.match(Account.new(**attrs))
    end
end
