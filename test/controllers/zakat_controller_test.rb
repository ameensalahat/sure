require "test_helper"

class ZakatControllerTest < ActionDispatch::IntegrationTest
  include BalanceTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true, "religion" => "islam"))
    @account = accounts(:depository)
  end

  test "redirects users without preview access" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))

    get zakat_url

    assert_redirected_to root_path
  end

  test "shows every number of a due result" do
    line = Zakat::Line.new(account: @account, label: "Checking", treatment: :zakatable,
      amount: Money.new(40_000, "USD"), reason: nil, question_key: nil, evidence: "IslamQA 130487: what is held to sell is trade goods")
    stub_result(
      status: :due, lines: [ Zakat::Calculator::Row.new(line: line, converted_amount: Money.new(40_000, "USD")) ],
      net: Money.new(40_000, "USD"), nisab: Money.new(10_000, "USD"),
      zakat_due: Money.new(1_000, "USD"), already_paid: Money.new(200, "USD"), remaining: Money.new(800, "USD"),
      start_date: Date.new(2025, 6, 12), zakat_date: Date.new(2026, 6, 1), madhhab: "hanafi",
      nisab_detail: { basis: "gold_85g", gold_per_gram: Money.new(118, "USD"), silver_per_gram: nil, source: :rates },
      hawl_detail: { net_at_start: Money.new(30_000, "USD"), nisab_at_start: Money.new(9_000, "USD"),
                     net_at_end: Money.new(40_000, "USD"), nisab_at_end: Money.new(10_000, "USD"), reached_zero_on: nil }
    )

    get zakat_url

    assert_response :success
    [ 1_000, 800, 200, 40_000, 30_000, 10_000, 118 ].each do |amount|
      assert_includes response.body, Money.new(amount, "USD").format
    end
    assert_includes response.body, "Zakat is due"
    assert_select "form[action=?]", zakat_payments_path
  end

  test "each line hides its reason and source behind an info button; the steps behind the amount are folded" do
    line = Zakat::Line.new(account: @account, label: "Checking", treatment: :zakatable,
      amount: Money.new(40_000, "USD"), reason: nil, question_key: nil, evidence: "IslamQA 130487: what is held to sell is trade goods")
    stub_result(
      status: :due, lines: [ Zakat::Calculator::Row.new(line: line, converted_amount: Money.new(40_000, "USD"), percent: BigDecimal(100)) ],
      net: Money.new(40_000, "USD"), nisab: Money.new(10_000, "USD"), add_back: Money.new(0, "USD"), purify_total: Money.new(0, "USD"),
      zakat_due: Money.new(1_000, "USD"), already_paid: Money.new(0, "USD"), remaining: Money.new(1_000, "USD"),
      zakat_date: Date.new(2026, 6, 1), madhhab: "hanafi",
      nisab_detail: { basis: "gold_85g", gold_per_gram: Money.new(118, "USD"), silver_per_gram: nil, source: :rates }
    )

    get zakat_url

    assert_select "button[aria-controls='zakat-line-why-0'][aria-expanded='false'][data-action='zakat-page#toggle']"
    assert_select "#zakat-line-why-0[hidden]" do
      assert_select "p", text: I18n.t("zakat.explanation.treatments.zakatable")
      assert_select "a[href='https://islamqa.info/ar/answers/130487'][target='_blank']", text: /IslamQA 130487/
    end
    assert_select "details:not([open]) summary", text: I18n.t("zakat.show.why_this_amount")
    assert_includes response.body, I18n.t("zakat.calculation_steps.debts.deducted")
    assert_select "a[href='https://www.dar-alifta.org/ar/fatwa/details/15928']"
    assert_not_includes response.body, I18n.t("zakat.calculation_steps.add_back")
  end

  test "the review comes first on every visit, prefilled; the page follows once it is confirmed" do
    house = @user.family.accounts.create!(name: "House", accountable: Property.new, balance: 1, currency: "USD", owner: @user)
    answered = review_question(house, answer: "no")
    suggested = review_question(@account, answer: nil, suggested: "no")
    stub_result(status: :due, zakat_date: Date.new(2026, 6, 1), pending_questions: [ suggested ], review: [ answered, suggested ])

    get zakat_url

    assert_response :success
    assert_select "form[action=?]", zakat_answers_path do
      assert_select "select[name=?] option[selected][value=no]", "zakat_review[answers][hold_to_sell][#{house.id}]"
      assert_select "select[name=?] option[selected][value=no]", "zakat_review[answers][hold_to_sell][#{@account.id}]"
    end
    assert_select "h2", text: I18n.t("zakat.show.summary"), count: 0

    @user.update!(preferences: @user.preferences.merge("religion" => "islam", "zakat" => { "enabled" => true }))
    Zakat::Questions.any_instance.stubs(:save!).returns(true)
    patch zakat_answers_url, params: { zakat_review: { answers: { hold_to_sell: { house.id => "no", @account.id => "no" } } } }
    get zakat_url

    assert_select "h2", text: I18n.t("zakat.show.summary")
    assert_select "form[action=?]", zakat_answers_path
    assert_includes response.body, I18n.t("zakat.show.pending_questions", count: 1)
  end

  test "continuing the review without changes keeps the saved answers" do
    zakat_date = Date.current
    @user.update!(preferences: @user.preferences.merge("religion" => "islam", "zakat" => { "enabled" => true }))
    Zakat::Settings.new(@user).update!(zakat_date: zakat_date)
    house = @user.family.accounts.create!(name: "House", accountable: Property.new, balance: 1, currency: "USD", owner: @user)
    create_balance(account: house, date: zakat_date, balance: 1)
    Zakat::Settings.new(@user).answer!(:hold_to_sell, account: house, value: "no")
    stub_result(status: :due, zakat_date: zakat_date)
    Zakat::Questions.any_instance.unstub(:review)

    get zakat_url
    assert_select "select[name=?] option[selected][value=no]", "zakat_review[answers][hold_to_sell][#{house.id}]"

    patch zakat_answers_url, params: { zakat_review: { answers: { hold_to_sell: { house.id => "no" } } } }
    assert_redirected_to zakat_path
    assert_equal "no", Zakat::Settings.new(@user.reload).answer_for(:hold_to_sell, account: house)

    get zakat_url
    assert_select "h2", text: I18n.t("zakat.show.summary")
  end

  test "shows the result under the other nisab basis" do
    alternative = Zakat::Result.new(status: :due, nisab: Money.new(2_000, "USD"), zakat_due: Money.new(250, "USD"),
      remaining: Money.new(250, "USD"), nisab_detail: { basis: "silver_595g", gold_per_gram: nil, silver_per_gram: nil, source: :rates })
    stub_result(status: :not_due, reason: :below_nisab_at_start, zakat_date: Date.new(2026, 6, 1), alternative: alternative,
      nisab_detail: { basis: "gold_85g", gold_per_gram: Money.new(118, "USD"), silver_per_gram: nil, source: :rates })

    get zakat_url

    assert_response :success
    assert_includes response.body, I18n.t("zakat.show.alternative", basis: I18n.t("zakat.show.bases.silver_595g"))
    assert_includes response.body, Money.new(250, "USD").format
    assert_includes response.body, I18n.t("zakat.show.statuses.due")
  end

  test "offers to give away interest from an account the user owns" do
    @account.update!(owner: @user)
    line = Zakat::Line.new(account: @account, label: "Checking (interest)", treatment: :purify,
      amount: Money.new(600, "USD"), reason: :conventional_interest, question_key: nil, evidence: "IIFA 10 (10/2)")
    stub_result(status: :due, zakat_date: Date.new(2026, 6, 1),
      lines: [ Zakat::Calculator::Row.new(line: line, converted_amount: Money.new(300, "USD"), percent: BigDecimal(50)) ])

    get zakat_url

    assert_select "form[action=?]", zakat_purifications_path do
      assert_select "input[name=?][value=?]", "zakat_purification[amount]", "600.0"
    end
  end

  test "no purification form for interest in someone else's account" do
    @account.update!(owner: users(:family_member))
    line = Zakat::Line.new(account: @account, label: "Checking (interest)", treatment: :purify,
      amount: Money.new(600, "USD"), reason: :conventional_interest, question_key: nil, evidence: "IIFA 10 (10/2)")
    stub_result(status: :due, zakat_date: Date.new(2026, 6, 1),
      lines: [ Zakat::Calculator::Row.new(line: line, converted_amount: Money.new(300, "USD"), percent: BigDecimal(50)) ])

    get zakat_url

    assert_select "form[action=?]", zakat_purifications_path, count: 0
  end

  test "explains missing gold and silver prices" do
    stub_result(status: :missing_prices, reason: :missing_prices, madhhab: "hanafi", zakat_date: Date.new(2026, 6, 1),
      nisab_detail: { basis: "gold_85g", gold_per_gram: nil, silver_per_gram: nil, source: :missing })

    get zakat_url

    assert_response :success
    assert_includes response.body, "does not supply gold/silver prices"
  end

  test "zakat turned off sends the user to the settings form" do
    stub_result(status: :disabled)

    get zakat_url

    assert_redirected_to edit_zakat_settings_path
  end

  test "the nav shows zakat only to preview users whose religion is Islam" do
    @user.update!(preferences: @user.preferences.except("religion"))
    get root_url
    assert_select "a[href=?]", zakat_path, count: 0

    @user.update!(preferences: @user.reload.preferences.merge("religion" => "other"))
    get root_url
    assert_select "a[href=?]", zakat_path, count: 0

    @user.update!(preferences: @user.reload.preferences.merge("religion" => "islam"))
    get root_url
    assert_select "a[href=?]", zakat_path

    @user.update!(preferences: @user.reload.preferences.merge("preview_features_enabled" => false))
    get root_url
    assert_select "a[href=?]", zakat_path, count: 0
  end

  test "every zakat page sends users without Islam set to Preferences" do
    @user.update!(preferences: @user.preferences.merge("religion" => "other", "zakat" => { "enabled" => true }))

    [ zakat_url, edit_zakat_settings_url, zakat_past_years_url ].each do |url|
      get url
      assert_redirected_to settings_preferences_path
    end
    patch zakat_answers_url, params: { zakat_review: { answers: {} } }
    assert_redirected_to settings_preferences_path
  end

  test "an owner who has not set the shares sees the shares form and no totals" do
    stub_result(status: :needs_ownership, madhhab: "hanafi", zakat_date: Date.new(2026, 6, 1), ownership_needed: [ @account ])

    get zakat_url

    assert_response :success
    assert_includes response.body, I18n.t("zakat.show.statuses.needs_ownership")
    assert_select "form[action=?]", zakat_ownership_path(@account) do
      assert_select "input[name=?]", "zakat_ownership[members][#{users(:family_member).id}]"
      assert_select "button[name=all_mine]"
    end
    assert_select "h2", text: I18n.t("zakat.show.totals"), count: 0
  end

  test "a member waiting for the owner sees who they wait for and no totals" do
    theirs = @user.family.accounts.create!(name: "Their savings", accountable: Depository.new, balance: 1, currency: "USD", owner: users(:family_member))
    stub_result(status: :waiting_for_owner, madhhab: "hanafi", zakat_date: Date.new(2026, 6, 1), waiting_on: [ theirs ])

    get zakat_url

    assert_response :success
    assert_includes response.body, I18n.t("zakat.show.waiting_for_owner", owner: users(:family_member).display_name, account: "Their savings")
    assert_select "h2", text: I18n.t("zakat.show.totals"), count: 0
  end

  test "shows the next zakat date, the estimate for it and the link to previous years" do
    upcoming = Zakat::Result.new(status: :due, zakat_date: Date.new(2027, 5, 21), estimate: true, early_payment: true,
      zakat_due: Money.new(300, "USD"), remaining: Money.new(300, "USD"))
    stub_result(status: :due, zakat_date: Date.new(2026, 6, 1), next_due_date: Date.new(2027, 5, 21), upcoming: upcoming)

    get zakat_url

    assert_includes response.body, I18n.t("zakat.show.upcoming", date: I18n.l(Date.new(2027, 5, 21), format: :long))
    assert_includes response.body, ERB::Util.html_escape(I18n.t("zakat.show.estimate_early", date: I18n.l(Date.new(2027, 5, 21), format: :long)))
    assert_select "a[href=?]", zakat_past_years_path
  end

  test "a zakat date still ahead is marked as an estimate" do
    stub_result(status: :due, zakat_date: Date.new(2027, 5, 21), estimate: true, early_payment: true)

    get zakat_url

    assert_includes response.body, ERB::Util.html_escape(I18n.t("zakat.show.estimate_early", date: I18n.l(Date.new(2027, 5, 21), format: :long)))
  end

  private
    def review_question(account, answer:, suggested: nil)
      Zakat::Question.new(key: :hold_to_sell, account: account, security: nil, answer: answer, suggested: suggested,
        options: %w[yes no].map { |value| { value: value, label_key: "zakat.answers.questions.hold_to_sell.options.#{value}" } })
    end

    def stub_result(review: [], **attrs)
      defaults = Zakat::Result.members.index_with { nil }.merge(lines: [], pending_questions: [], ownership_needed: [], waiting_on: [])
      Zakat::Calculator.any_instance.stubs(:result).returns(Zakat::Result.new(**defaults.merge(attrs)))
      Zakat::Questions.any_instance.stubs(:review).returns(review)
    end
end
