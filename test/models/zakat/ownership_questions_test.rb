require "test_helper"

class Zakat::OwnershipQuestionsTest < ActiveSupport::TestCase
  # Classifies each account as the given treatments, whoever asks.
  class FakeRules
    def initialize(treatments_by_id)
      @treatments_by_id = treatments_by_id
    end

    def classify(account, settings:, valuation:)
      @treatments_by_id.fetch(account.id, []).map { |treatment| Zakat::OwnershipQuestionsTest.line(account, treatment) }
    end
  end

  def self.line(account, treatment)
    Zakat::Line.new(account: account, label: account.name, treatment: treatment,
      amount: Money.new(1_000, account.currency), reason: nil, question_key: nil, evidence: "test")
  end

  setup do
    @family = families(:dylan_family)
    @owner = users(:family_admin)
    @member = users(:family_member)
    @account = accounts(:depository) # owned by family_admin, shared with family_member
  end

  test "the owner is asked about a shared zakatable account until the split is confirmed" do
    lines = [ line(@account, :zakatable) ]

    assert_equal [ @account ], questions(@owner, lines).for_owner

    Zakat::Ownership.new(user: @owner, family: @family).confirm_split!(@account, {})
    assert_empty questions(@owner, lines).for_owner
  end

  test "a shared account with only exempt lines is never asked about" do
    assert_empty questions(@owner, [ line(@account, :exempt) ]).for_owner
    assert_empty questions(@member, [], rules({ @account.id => [ :exempt ] })).waiting_on
  end

  test "an account shared with nobody is never asked about" do
    @account.account_shares.destroy_all

    assert_empty questions(@owner, [ line(@account.reload, :zakatable) ]).for_owner
  end

  test "a member waits for the owner of a shared zakatable account" do
    assert_equal [ @account ], questions(@member, [], rules({ @account.id => [ :zakatable ] })).waiting_on
    assert_empty questions(@member, [ line(@account, :zakatable) ]).for_owner

    Zakat::Ownership.new(user: @owner, family: @family).confirm_split!(@account, @member.id => 40)
    assert_empty questions(@member, [], rules({ @account.id => [ :zakatable ] })).waiting_on
  end

  test "the owner does not wait on their own account" do
    assert_empty questions(@owner, [], rules({ @account.id => [ :zakatable ] })).waiting_on
  end

  private
    def line(account, treatment) = self.class.line(account, treatment)

    def rules(treatments_by_id) = FakeRules.new(treatments_by_id)

    def questions(user, lines, rule_set = rules({}))
      Zakat::OwnershipQuestions.new(user: user, family: @family, lines: lines,
        valuation: Zakat::Valuation.new(as_of: Date.current), rule_set: rule_set)
    end
end
