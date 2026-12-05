require "test_helper"

class Zakat::AssetSuggestionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @zakat_date = Date.current - 1.day
    @user.update!(ai_enabled: true, preferences: { "preview_features_enabled" => true,
                                 "religion" => "islam", "zakat" => { "enabled" => true, "madhhab" => "hanafi", "zakat_date" => @zakat_date.iso8601 } })
    @family = @user.family
    @box = @family.accounts.create!(name: "Box", accountable: OtherAsset.new, balance: 1_000, currency: "USD", owner: @user)
    @box.balances.create!(date: @zakat_date - 30, balance: 1_000, cash_balance: 0, currency: "USD")
    use_ai_routes
  end

  test "a clear suggestion is offered and nothing is saved" do
    model_says("subtype", "receivable", "pay me back")
    before = zakat_lines

    suggest("My sister will pay me back next month")

    assert_response :success
    assert_select "turbo-frame##{frame_id}"
    assert_select "button[data-zakat-asset-suggestion-kind-param=receivable]"
    assert_includes response.body, I18n.t("zakat.answers.questions.other_asset_kind.options.receivable")
    assert_nil @box.reload.subtype
    assert_nil settings.answer_for(:other_asset_kind, account: @box)
    assert_equal before, zakat_lines, "a suggestion alone doesn't change the calculation"
  end

  test "a loan of unclear direction asks who owes whom" do
    model_says("clarify", "debt_direction", nil)

    suggest("Money from the family loan")

    assert_includes response.body, I18n.t("zakat.asset_suggestions.create.questions.debt_direction")
    assert_select "button[data-zakat-asset-suggestion-kind-param]", count: 0
  end

  test "a clear loan clause settles the direction the model left open" do
    model_says("clarify", "debt_direction", nil)

    suggest("I lent my cousin money and he still owes me")

    assert_select "button[data-zakat-asset-suggestion-kind-param=receivable]"
  end

  test "gold held for resale is offered as goods for resale" do
    model_says("route", "gold", "gold coins")

    suggest("Shop stock: gold coins held for resale to customers")

    assert_select "button[data-zakat-asset-suggestion-kind-param=trade_goods]"
    assert_not_includes response.body, I18n.t("zakat.asset_suggestions.create.destination", type: "Gold (physical or digital)")
  end

  test "a possible duplicate asks before anything is chosen" do
    model_says("clarify", "duplicate_coverage", "already recorded in Sure")

    suggest("Savings that are already recorded in Sure under my bank")

    assert_includes response.body, I18n.t("zakat.asset_suggestions.create.questions.duplicate_coverage")
    assert_select "button[data-zakat-asset-suggestion-kind-param]", count: 0
  end

  test "a Sure account type is shown as guidance only" do
    model_says("route", "checking", "checking account")
    before = zakat_lines

    suggest("The balance of a checking account I never added")

    assert_includes response.body, I18n.t("zakat.asset_suggestions.create.destination", type: Depository::SUBTYPES["checking"][:long])
    assert_select "button[data-zakat-asset-suggestion-kind-param]", count: 0
    assert_equal "OtherAsset", @box.reload.accountable_type
    assert_equal before, zakat_lines
  end

  test "invalid model output shows the manual message" do
    model_says("subtype", "receivable", "words the user never wrote")

    suggest("A painting")

    assert_response :success
    assert_includes response.body, I18n.t("zakat.asset_suggestions.create.errors.failed")
  end

  test "an API failure shows the manual message" do
    Ai::Transport::Compatible.any_instance.expects(:generate_json).raises(Ai::Error::Upstream, "unavailable")

    suggest("A painting")

    assert_response :success
    assert_includes response.body, I18n.t("zakat.asset_suggestions.create.errors.failed")
  end

  test "another member's asset is not found and nothing is sent" do
    theirs = @family.accounts.create!(name: "Theirs", accountable: OtherAsset.new, balance: 1, currency: "USD", owner: users(:family_member))
    Ai::Transport::Compatible.any_instance.expects(:generate_json).never

    post zakat_asset_suggestion_url(theirs), params: description_params(theirs, "A painting")

    assert_response :not_found
  end

  test "AI turned off for the user sends nothing" do
    @user.update!(ai_enabled: false)
    Ai::Transport::Compatible.any_instance.expects(:generate_json).never

    suggest("A painting")

    assert_response :redirect
  end

  test "the review form offers the button beside manual selection only when AI can run" do
    get zakat_url
    assert_select "select[name='zakat_review[answers][other_asset_kind][#{@box.id}]'] option[value=other]"
    assert_select "button[formaction='#{zakat_asset_suggestion_path(@box)}']"

    use_no_ai
    get zakat_url
    assert_select "select[name='zakat_review[answers][other_asset_kind][#{@box.id}]'] option[value=other]"
    assert_select "button[formaction='#{zakat_asset_suggestion_path(@box)}']", count: 0
  end

  test "a confirmed kind is saved through the answers flow" do
    patch zakat_answers_url, params: { zakat_review: { answers: { other_asset_kind: { @box.id => "receivable" } } } }

    assert_redirected_to zakat_url
    assert_equal "receivable", @box.reload.subtype
  end

  private
    def model_says(decision, target_id, evidence)
      Ai::Transport::Compatible.any_instance.expects(:generate_json)
        .returns("decision" => decision, "target_id" => target_id, "evidence" => evidence)
    end

    def suggest(description)
      post zakat_asset_suggestion_url(@box), params: description_params(@box, description), headers: { "Turbo-Frame" => frame_id }
    end

    def description_params(account, description)
      { zakat_review: { answers: { other_asset_other: { account.id => description }, other_asset_kind: { account.id => "other" } } } }
    end

    def frame_id = ActionView::RecordIdentifier.dom_id(@box, :zakat_asset_suggestion)

    def settings = Zakat::Settings.new(@user.reload)

    def zakat_lines
      Zakat::Calculator.new(user: @user.reload, family: @family).result.lines.map do |row|
        line = row.respond_to?(:line) ? row.line : row
        [ line.account.id, line.treatment, line.question_key ]
      end
    end
end
