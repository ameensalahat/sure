# The accounts a user pays zakat on, and their share of each: the ones they
# own (minus what members hold) and the ones they hold a share of. Sharing
# and include_in_finances on their own decide nothing. Disabled accounts are
# included (they may have held money on the zakat date); deleted ones are not.
class Zakat::Ownership
  attr_reader :user, :family

  def initialize(user:, family:)
    @user = user
    @family = family
  end

  def accounts
    @accounts ||= begin
      held = AccountOwnership.where(user_id: user.id).select(:account_id)
      candidates = family.accounts.historical
        .where(owner_id: user.id)
        .or(family.accounts.historical.where(id: held))
        .includes(:accountable, :account_shares, :account_ownerships)
        .order(:name)

      candidates.select { |account| percent_for(account).positive? }
    end
  end

  def percent_for(account)
    account.ownership.percent_for(user)
  end

  # { account_id => percent } for the accounts above.
  def percents
    accounts.to_h { |account| [ account.id, percent_for(account) ] }
  end
end
