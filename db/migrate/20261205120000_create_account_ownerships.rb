# Each non-owner member's share of a jointly owned account, used only by
# zakat. The owner's share is 100 minus the others and is never stored, so
# an account without rows is fully the owner's.
class CreateAccountOwnerships < ActiveRecord::Migration[8.1]
  def change
    create_table :account_ownerships, id: :uuid do |t|
      t.references :account, null: false, type: :uuid, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, type: :uuid, foreign_key: { on_delete: :cascade }
      t.decimal :percent, precision: 5, scale: 2, null: false
      t.timestamps
    end

    add_index :account_ownerships, [ :account_id, :user_id ], unique: true
    add_check_constraint :account_ownerships, "percent > 0 AND percent <= 100", name: "chk_account_ownerships_percent_range"
  end
end
