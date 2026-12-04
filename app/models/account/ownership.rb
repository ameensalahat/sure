# Who owns how much of one account. Only non-owner members' shares are
# stored; the owner keeps the rest. A share counts only while the account is
# still shared with that member, so unsharing returns it to the owner.
class Account::Ownership
  class InvalidShare < ArgumentError; end

  attr_reader :account

  def initialize(account)
    @account = account
  end

  # { user_id => percent } for members other than the owner.
  def member_percents
    shared_ids = account.account_shares.map(&:user_id)

    account.account_ownerships
      .select { |row| row.user_id != account.owner_id && shared_ids.include?(row.user_id) }
      .to_h { |row| [ row.user_id, row.percent ] }
  end

  def owner_percent
    BigDecimal(100) - member_percents.values.sum(BigDecimal(0))
  end

  def percent_for(user)
    user_id = user.respond_to?(:id) ? user.id : user
    return owner_percent if user_id == account.owner_id

    member_percents.fetch(user_id, BigDecimal(0))
  end

  # { user_id => percent }, owner first.
  def breakdown
    { account.owner_id => owner_percent }.merge(member_percents)
  end

  # member_percents: { user_id => percent }. A blank or zero percent removes
  # that member's share; members left out keep none. Raises InvalidShare for
  # a member the account isn't shared with, a percent outside 0..100, or a
  # total above 100 (Account::Ownership::InvalidShare).
  def replace!(member_percents)
    shared_ids = account.account_shares.pluck(:user_id).map(&:to_s)

    shares = member_percents.to_h.each_with_object({}) do |(user_id, percent), result|
      next if user_id.to_s == account.owner_id.to_s || percent.blank?

      value = parse_percent(percent)
      next if value.zero?
      raise InvalidShare, "Ownership share must be between 0 and 100" unless value.positive? && value <= 100
      raise InvalidShare, "Account is not shared with this member" unless shared_ids.include?(user_id.to_s)

      result[user_id.to_s] = value
    end
    raise InvalidShare, "Ownership shares add up to more than 100%" if shares.values.sum(BigDecimal(0)) > 100

    AccountOwnership.transaction do
      account.account_ownerships.where.not(user_id: shares.keys).delete_all
      shares.each do |user_id, percent|
        row = account.account_ownerships.find_or_initialize_by(user_id: user_id)
        row.update!(percent: percent)
      end
    end

    account.account_ownerships.reset
    account.account_shares.reset
    self
  end

  private
    def parse_percent(percent)
      BigDecimal(percent.to_s)
    rescue ArgumentError
      raise InvalidShare, "Ownership share must be a number"
    end
end
