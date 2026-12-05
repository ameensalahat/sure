# The accounts a user pays zakat on, and their share of each: the ones they
# own (minus what members hold) and the ones they hold a share of. Sharing
# and include_in_finances on their own decide nothing. Disabled accounts are
# included (they may have held money on the zakat date); deleted ones are not.
#
# Sharing is not co-owning: with the family's default sharing every account
# is shared, so the owner confirms each shared account's split once (all
# theirs is one click). The confirmation is kept on the owner's preferences,
# under its own key, as { account_id => { "confirmed_at", "member_ids" } },
# and is asked again only when the members it is shared with change.
class Zakat::Ownership
  MARKER_KEY = "zakat_ownership".freeze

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

  # True when the account is shared with members and its owner has not
  # confirmed a split for exactly those members.
  def needs_split?(account)
    members = self.class.member_ids(account)
    return false if members.empty?

    confirmed = self.class.marker_for(account)
    confirmed.nil? || Array(confirmed["member_ids"]).map(&:to_s).sort != members
  end

  # Owner only. member_percents: { user_id => percent }; empty keeps 100% for
  # the owner. Raises Account::Ownership::InvalidShare like the sharing page.
  def confirm_split!(account, member_percents)
    raise Account::Ownership::InvalidShare, "Only the account owner sets the shares" unless account.owned_by?(user)

    AccountOwnership.transaction do
      account.ownership.replace!(member_percents)
      self.class.mark_confirmed!(account)
    end
  end

  def self.member_ids(account)
    account.account_shares.map { |share| share.user_id.to_s }.reject { |id| id == account.owner_id.to_s }.uniq.sort
  end

  def self.marker_for(account)
    markers = account.owner&.preferences&.dig(MARKER_KEY)
    markers.is_a?(Hash) ? markers[account.id.to_s] : nil
  end

  # Records that the owner confirmed the split for the current members.
  def self.mark_confirmed!(account)
    account.owner.with_locked_preferences do |prefs|
      markers = prefs[MARKER_KEY].is_a?(Hash) ? prefs[MARKER_KEY] : {}
      prefs[MARKER_KEY] = markers.merge(
        account.id.to_s => { "confirmed_at" => Time.current.iso8601, "member_ids" => member_ids(account) }
      )
    end
  end
end
