require "test_helper"

class Zakat::ExplanationTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:depository)
  end

  test "explains the treatment, reason, share and source" do
    explanation = Zakat::Explanation.new(row(:zakatable, reason: :islamic_institution, percent: BigDecimal(50)))

    assert_equal I18n.t("zakat.explanation.treatments.zakatable"), explanation.treatment
    assert_equal I18n.t("zakat.explanation.reasons.islamic_institution"), explanation.reason
    assert_equal "Your share is 50%.", explanation.share
    assert_equal "Source: Account types: Depository.", explanation.evidence
    assert_equal [ explanation.treatment, explanation.reason, explanation.share, explanation.evidence ].join(" "), explanation.to_s
  end

  test "a whole account has no share sentence and an unknown reason is humanized" do
    explanation = Zakat::Explanation.new(row(:exempt, reason: :something_new))

    assert_nil explanation.share
    assert_equal "Something new", explanation.reason
  end

  test "an old value asks to be updated" do
    stale = row(:zakatable).with(value_date: Date.new(2026, 1, 1), stale_value: true)

    assert_includes Zakat::Explanation.new(stale).to_s, I18n.l(Date.new(2026, 1, 1), format: :long)
    assert_nil Zakat::Explanation.new(row(:zakatable)).stale_value
  end

  test "the summary leaves out the evidence note, which links as sources" do
    explanation = Zakat::Explanation.new(row(:exempt, reason: :personal_use, evidence: "Bukhari 1464: no zakat on what is kept for personal use"))

    assert_equal [ explanation.treatment, explanation.reason ].join(" "), explanation.summary
    assert_equal [ "https://sunnah.com/bukhari:1464" ], explanation.sources.map(&:url)
    assert_not explanation.no_ruling?
  end

  test "a line waiting for an answer with no source has no confirmed ruling" do
    assert Zakat::Explanation.new(row(:needs_answer, evidence: "Items not calculated: hsa")).no_ruling?
    assert_not Zakat::Explanation.new(row(:needs_answer, evidence: "Bukhari 1464; IslamQA 130487: depends on whether it is held to sell")).no_ruling?
    assert_not Zakat::Explanation.new(row(:zakatable)).no_ruling?
  end

  test "every treatment and every reason the Hanafi rules give has a sentence" do
    %i[zakatable exempt deductible needs_answer purify].each do |treatment|
      assert I18n.exists?("zakat.explanation.treatments.#{treatment}"), treatment
    end
    source = Rails.root.join("app/models/zakat/madhhab/hanafi/account_rules.rb").read
    source.scan(/reason: :(\w+)/).flatten.uniq.each do |reason|
      assert I18n.exists?("zakat.explanation.reasons.#{reason}"), reason
    end
  end

  private
    def row(treatment, reason: nil, percent: BigDecimal(100), evidence: "Account types: Depository")
      line = Zakat::Line.new(account: @account, label: @account.name, treatment: treatment, amount: Money.new(100, "USD"),
        reason: reason, question_key: nil, evidence: evidence)
      Zakat::Calculator::Row.new(line: line, converted_amount: Money.new(100, "USD"), percent: percent)
    end
end
