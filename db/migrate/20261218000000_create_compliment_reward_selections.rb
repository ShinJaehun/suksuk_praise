class CreateComplimentRewardSelections < ActiveRecord::Migration[7.1]
  def change
    add_column :classrooms, :weekly_compliment_reward_enabled, :boolean, default: false, null: false
    add_column :classrooms, :monthly_compliment_reward_enabled, :boolean, default: false, null: false

    create_table :compliment_reward_selections do |t|
      t.references :classroom, null: false, foreign_key: true, index: false
      t.string :period, null: false
      t.date :period_start_on, null: false
      t.integer :student_count, null: false
      t.integer :compliment_count, null: false
      t.jsonb :selected_counts, null: false, default: {}
      t.timestamps

      t.index [ :classroom_id, :period, :period_start_on ], unique: true,
        name: "idx_compliment_reward_selection_period"
    end

    add_index :user_coupons,
      [ :user_id, :classroom_id, :issuance_basis, :basis_tag, :period_start_on ],
      unique: true,
      where: "basis_tag IN ('weekly_reward', 'monthly_reward')",
      name: "idx_uc_reward_period_uniqueness"
  end
end
