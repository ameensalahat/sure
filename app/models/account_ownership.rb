# A non-owner member's share of an account, in percent. Used only by zakat;
# net worth, reports and budgets ignore it.
class AccountOwnership < ApplicationRecord
  belongs_to :account
  belongs_to :user

  validates :percent, numericality: { greater_than: 0, less_than_or_equal_to: 100 }
  validates :user_id, uniqueness: { scope: :account_id }
end
