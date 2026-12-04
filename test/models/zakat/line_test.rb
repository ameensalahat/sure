require "test_helper"

class Zakat::LineTest < ActiveSupport::TestCase
  test "security defaults to nil so account-level lines can leave it out" do
    line = Zakat::Line.new(account: nil, label: "Wallet", treatment: :zakatable, amount: Money.new(5, "USD"),
      reason: nil, question_key: nil, evidence: "test")

    assert_nil line.security
    assert_equal :zakatable, line.treatment
  end

  test "a holding-level line carries its security" do
    security = Security.new(ticker: "AAPL")
    line = Zakat::Line.new(account: nil, security: security, label: "AAPL", treatment: :needs_answer, amount: nil,
      reason: nil, question_key: :share_intent, evidence: "test")

    assert_same security, line.security
    assert_same security, line.with(treatment: :zakatable).security
  end
end
