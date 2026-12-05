require "test_helper"

class Zakat::AssetTypeSuggesterTest < ActiveSupport::TestCase
  Suggester = Zakat::AssetTypeSuggester
  # The pilot's synthetic records, the model's decision for each and the expected outcome.
  FIXTURES = JSON.parse(Rails.root.join("test/fixtures/files/zakat/other_asset_routing.json").read)
  GEMINI_URL = "#{Ai::LegacyEnvConfig::GEMINI_BASE_URL}/chat/completions".freeze

  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
    use_ai_routes
  end

  FIXTURES.each do |fixture|
    test "pilot fixture #{fixture["id"]}" do
      record = fixture["record"].symbolize_keys
      sent = nil
      Ai::Transport::Compatible.any_instance.expects(:generate_json).with do |_model, **request|
        sent = request
      end.returns(fixture["decision"])

      outcome = suggester.suggest(**record)

      assert_equal fixture["expected"], signature(outcome)
      assert_equal fixture["record"], JSON.parse(sent[:input]), "only the name and description are sent"
      assert_equal Suggester::SCHEMA, sent[:schema]
    end
  end

  test "every catalog type maps to a kind this branch accepts" do
    assert_equal Suggester::CATALOG["dropdown"].map { _1["id"] }.sort, Suggester::KIND_FOR.keys.sort
    assert_equal OtherAsset::SUBTYPES.keys.sort, Suggester::KIND_FOR.values.sort
    Suggester::CASES.each_value do |item|
      assert Suggester::KIND_FOR.key?(item["category_id"]), item["id"] if item["category_id"]
    end
    assert_equal "trade_goods", Suggester::KIND_FOR["trade_inventory"]
    assert_equal "gold_silver", Suggester::KIND_FOR["precious_metal"]
  end

  test "every destination is a Sure account type and subtype" do
    Suggester::ROUTES.each do |id, (account_type, subtype, _)|
      assert_includes Accountable::TYPES, account_type, id
      next unless subtype

      assert account_type.constantize::SUBTYPES.key?(subtype), "#{id}: #{account_type} has no #{subtype}"
    end
  end

  test "every question has a translation" do
    Suggester::QUESTIONS.each_key do |key|
      assert I18n.exists?("zakat.asset_suggestions.create.questions.#{key}", :en), key
    end
  end

  test "a blank record asks what it is without calling the model" do
    Ai::Transport::Compatible.any_instance.expects(:generate_json).never

    outcome = suggester.suggest(name: "", description: "   ")

    assert_equal :needs_clarification, outcome.status
    assert_equal "asset_type", outcome.question_key
  end

  test "invalid or unverifiable output is refused" do
    record = { name: "Balance", description: "A bank checking account." }
    valid = { "decision" => "route", "target_id" => "checking", "evidence" => "checking account" }
    [
      { "target_id" => "silver_account" },
      { "target_id" => "incoming_cheque" },
      { "evidence" => "unseen text" },
      { "evidence" => nil },
      { "evidence" => "x" * 161 },
      { "zakat_amount" => 32 },
      { "decision" => [], "target_id" => [] },
      { "decision" => "no_match", "target_id" => "checking" }
    ].each do |change|
      assert_raises(Suggester::InvalidOutput, change.inspect) { Suggester.resolve(valid.merge(change), record) }
    end
    assert_raises(Suggester::InvalidOutput) { Suggester.resolve("route", record) }
  end

  test "hedged resale wording keeps the gold suggestion" do
    record = { name: "Coins", description: "Gold coins I might have bought for resale." }

    outcome = Suggester.resolve({ "decision" => "route", "target_id" => "gold", "evidence" => "Gold coins" }, record)

    assert_equal [ "Investment", "gold" ], outcome.destination.values_at(:account_type, :subtype)
  end

  test "a hedged loan keeps the debt direction question" do
    record = { name: "Loan", description: "I lent him money and maybe he owes me." }

    outcome = Suggester.resolve({ "decision" => "clarify", "target_id" => "debt_direction", "evidence" => nil }, record)

    assert_equal "debt_direction", outcome.question_key
  end

  test "an API failure raises an error the form shows instead of a suggestion" do
    Ai::Transport::Compatible.any_instance.expects(:generate_json).raises(Ai::Error::Upstream, "unavailable")

    assert_raises(Suggester::Error) { suggester.suggest(name: "Box", description: "A painting") }
  end

  test "nothing is sent when the user has AI turned off" do
    @user.update!(ai_enabled: false)
    Ai::Transport::Compatible.any_instance.expects(:generate_json).never

    assert_raises(Suggester::Unavailable) { suggester.suggest(name: "Box", description: "A painting") }
  end

  test "Gemini gets the instructions, the record and the schema, with the key only in the header" do
    gemini = ai_model(name: "gemini-3.5-flash-lite", capabilities: %i[structured_output],
                      endpoint: ai_endpoint(name: "gemini", base_url: Ai::LegacyEnvConfig::GEMINI_BASE_URL, api_key: "gemini-test-key"))
    Ai::Config.override = AiTestHelper.build_ai_config([ gemini ], { classify_asset: %w[gemini/gemini-3.5-flash-lite] })
    reply = { decision: "subtype", target_id: "receivable", evidence: "pay me back" }
    stub_request(:post, GEMINI_URL)
      .with(headers: { "Authorization" => "Bearer gemini-test-key" })
      .to_return(status: 200, headers: { "Content-Type" => "application/json" }, body: {
        id: "c1", model: "gemini-3.5-flash-lite", choices: [ { index: 0, finish_reason: "stop",
          message: { role: "assistant", content: reply.to_json } } ],
        usage: { prompt_tokens: 10, completion_tokens: 5, total_tokens: 15 }
      }.to_json)

    outcome = suggester.suggest(name: "Sara", description: "She will pay me back next month")

    assert_equal "receivable", outcome.kind
    assert_requested(:post, GEMINI_URL) do |request|
      body = JSON.parse(request.body)
      user_messages = body["messages"].select { _1["role"] == "user" }
      assert_equal "gemini-3.5-flash-lite", body["model"]
      assert_equal [ { "name" => "Sara", "description" => "She will pay me back next month" } ], user_messages.map { JSON.parse(_1["content"]) }
      assert_equal "json_schema", body.dig("response_format", "type")
      assert_not_includes request.body, "gemini-test-key"
    end
  end

  test "GEMINI_API_KEY adds a Gemini route for the suggestion only" do
    with_env_overrides("GEMINI_API_KEY" => "gemini-test-key", "GEMINI_MODEL" => nil) do
      config = Ai::LegacyEnvConfig.build
      model = config.routes_for(:classify_asset).first.model

      assert_equal "gemini-3.5-flash-lite", model.name
      assert_equal Ai::LegacyEnvConfig::GEMINI_BASE_URL, model.endpoint.base_url
      assert(config.routes.except(:classify_asset).values.flatten.none? { _1.model.endpoint.name == "gemini" })
    end

    with_env_overrides("GEMINI_API_KEY" => "gemini-test-key", "GEMINI_MODEL" => "gemini-other") do
      assert_equal "gemini-other", Ai::LegacyEnvConfig.build.routes_for(:classify_asset).first.model.name
    end

    with_env_overrides("GEMINI_API_KEY" => nil) do
      assert_empty Ai::LegacyEnvConfig.build.routes_for(:classify_asset)
    end
  end

  private
    def suggester = Suggester.new(family: @family, user: @user)

    def signature(outcome)
      destination = outcome.destination || {}
      [ outcome.status.to_s, outcome.category_id, outcome.case_id, outcome.question_key, destination[:account_type], destination[:subtype] ]
    end
end
