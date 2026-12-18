# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_18_000000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "classroom_memberships", force: :cascade do |t|
    t.bigint "classroom_id", null: false
    t.datetime "created_at", null: false
    t.string "role", default: "student", null: false
    t.string "status", default: "active", null: false
    t.integer "student_number"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["classroom_id", "student_number"], name: "idx_classroom_memberships_active_student_number", unique: true, where: "(((role)::text = 'student'::text) AND ((status)::text = 'active'::text) AND (student_number IS NOT NULL))"
    t.index ["classroom_id", "user_id"], name: "index_classroom_memberships_on_classroom_id_and_user_id", unique: true
    t.index ["classroom_id"], name: "index_classroom_memberships_on_classroom_id"
    t.index ["user_id"], name: "index_classroom_memberships_on_one_active_student", unique: true, where: "(((role)::text = 'student'::text) AND ((status)::text = 'active'::text))"
    t.index ["user_id"], name: "index_classroom_memberships_on_user_id"
    t.check_constraint "role::text = ANY (ARRAY['teacher'::character varying::text, 'student'::character varying::text])", name: "chk_cm_role"
    t.check_constraint "status::text = ANY (ARRAY['active'::character varying::text, 'inactive'::character varying::text])", name: "chk_classroom_memberships_status"
    t.check_constraint "student_number IS NULL OR student_number > 0", name: "chk_classroom_memberships_student_number_positive"
  end

  create_table "classrooms", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "daily_compliment_king_enabled", default: true, null: false
    t.integer "grade", null: false
    t.string "message_policy", default: "replies_only", null: false
    t.boolean "monthly_compliment_king_enabled", default: false, null: false
    t.boolean "monthly_compliment_reward_enabled", default: false, null: false
    t.string "name"
    t.bigint "school_id", null: false
    t.string "student_login_token", null: false
    t.datetime "updated_at", null: false
    t.boolean "weekly_compliment_king_enabled", default: false, null: false
    t.boolean "weekly_compliment_reward_enabled", default: false, null: false
    t.index ["school_id"], name: "index_classrooms_on_school_id"
    t.index ["student_login_token"], name: "index_classrooms_on_student_login_token", unique: true
  end

  create_table "compliment_presets", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.integer "position", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index "user_id, lower((title)::text)", name: "idx_compliment_presets_active_user_title", unique: true, where: "(active = true)"
    t.index ["user_id", "active", "position", "id"], name: "idx_compliment_presets_user_active_position"
    t.index ["user_id"], name: "index_compliment_presets_on_user_id"
  end

  create_table "compliment_reward_selections", force: :cascade do |t|
    t.bigint "classroom_id", null: false
    t.integer "compliment_count", null: false
    t.datetime "created_at", null: false
    t.string "period", null: false
    t.date "period_start_on", null: false
    t.jsonb "selected_counts", default: {}, null: false
    t.integer "student_count", null: false
    t.datetime "updated_at", null: false
    t.index ["classroom_id", "period", "period_start_on"], name: "idx_compliment_reward_selection_period", unique: true
  end

  create_table "compliments", force: :cascade do |t|
    t.bigint "classroom_id", null: false
    t.bigint "compliment_preset_id"
    t.datetime "created_at", null: false
    t.datetime "given_at", null: false
    t.bigint "giver_id"
    t.string "reason"
    t.bigint "receiver_id"
    t.datetime "updated_at", null: false
    t.index ["classroom_id", "given_at"], name: "index_compliments_on_classroom_id_and_given_at"
    t.index ["classroom_id", "giver_id", "receiver_id", "given_at"], name: "idx_compliments_dup_guard"
    t.index ["classroom_id"], name: "index_compliments_on_classroom_id"
    t.index ["compliment_preset_id"], name: "index_compliments_on_compliment_preset_id"
    t.index ["giver_id"], name: "index_compliments_on_giver_id"
    t.index ["receiver_id"], name: "index_compliments_on_receiver_id"
  end

  create_table "coupon_events", force: :cascade do |t|
    t.string "action", null: false
    t.bigint "actor_id", null: false
    t.bigint "classroom_id", null: false
    t.bigint "coupon_template_id", null: false
    t.datetime "created_at", null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_coupon_id", null: false
    t.index ["action"], name: "index_coupon_events_on_action"
    t.index ["actor_id"], name: "index_coupon_events_on_actor_id"
    t.index ["classroom_id"], name: "index_coupon_events_on_classroom_id"
    t.index ["coupon_template_id"], name: "index_coupon_events_on_coupon_template_id"
    t.index ["created_at"], name: "index_coupon_events_on_created_at"
    t.index ["user_coupon_id"], name: "index_coupon_events_on_user_coupon_id"
  end

  create_table "coupon_templates", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "bucket", default: "personal", null: false
    t.datetime "created_at", null: false
    t.bigint "created_by_id", null: false
    t.string "default_image_key"
    t.bigint "source_template_id"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.integer "weight", default: 0, null: false
    t.index "created_by_id, bucket, lower((title)::text)", name: "idx_coupon_templates_owner_bucket_lower_title_uniqueness", unique: true
    t.index ["active"], name: "index_coupon_templates_on_active"
    t.index ["created_by_id", "bucket"], name: "index_coupon_templates_on_created_by_and_bucket"
    t.index ["created_by_id", "source_template_id"], name: "index_coupon_templates_on_creator_and_source", unique: true, where: "(source_template_id IS NOT NULL)"
    t.index ["created_by_id"], name: "index_coupon_templates_on_created_by_id"
  end

  create_table "coupon_use_requests", force: :cascade do |t|
    t.bigint "classroom_id", null: false
    t.datetime "created_at", null: false
    t.datetime "requested_at", null: false
    t.bigint "requested_by_id", null: false
    t.datetime "resolved_at"
    t.bigint "resolved_by_id"
    t.integer "status", default: 0, null: false
    t.bigint "student_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_coupon_id", null: false
    t.index ["classroom_id"], name: "index_coupon_use_requests_on_classroom_id"
    t.index ["requested_by_id"], name: "index_coupon_use_requests_on_requested_by_id"
    t.index ["resolved_by_id"], name: "index_coupon_use_requests_on_resolved_by_id"
    t.index ["student_id"], name: "index_coupon_use_requests_on_student_id"
    t.index ["user_coupon_id"], name: "idx_coupon_use_requests_pending_unique", unique: true, where: "(status = 0)"
    t.index ["user_coupon_id"], name: "index_coupon_use_requests_on_user_coupon_id"
  end

  create_table "public_holidays", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.string "name", null: false
    t.string "source", null: false
    t.datetime "updated_at", null: false
    t.index ["date", "name", "source"], name: "index_public_holidays_on_date_and_name_and_source", unique: true
  end

  create_table "school_closures", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "ends_on", null: false
    t.string "name", null: false
    t.bigint "school_id", null: false
    t.date "starts_on", null: false
    t.datetime "updated_at", null: false
    t.index ["school_id", "starts_on", "ends_on"], name: "index_school_closures_on_school_id_and_starts_on_and_ends_on"
  end

  create_table "school_memberships", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "role", default: 0, null: false
    t.bigint "school_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["school_id"], name: "index_school_memberships_on_school_id"
    t.index ["user_id"], name: "index_school_memberships_on_user_id", unique: true
  end

  create_table "schools", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "color_key", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["active"], name: "index_schools_on_active"
  end

  create_table "student_activity_notes", force: :cascade do |t|
    t.bigint "author_id", null: false
    t.text "body", null: false
    t.bigint "classroom_id", null: false
    t.datetime "created_at", null: false
    t.datetime "occurred_at", null: false
    t.bigint "source_id", null: false
    t.string "source_type", null: false
    t.bigint "student_id", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_student_activity_notes_on_author_id"
    t.index ["classroom_id"], name: "index_student_activity_notes_on_classroom_id"
    t.index ["source_type", "source_id", "author_id"], name: "idx_activity_notes_source_author", unique: true
    t.index ["student_id", "occurred_at"], name: "idx_activity_notes_student_occurred"
    t.index ["student_id"], name: "index_student_activity_notes_on_student_id"
  end

  create_table "user_coupons", force: :cascade do |t|
    t.string "basis_tag"
    t.bigint "classroom_id", null: false
    t.bigint "coupon_template_id", null: false
    t.datetime "created_at", null: false
    t.string "issuance_basis", default: "daily", null: false
    t.datetime "issued_at", null: false
    t.bigint "issued_by_id"
    t.date "period_start_on", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.datetime "used_at"
    t.bigint "user_id", null: false
    t.index ["classroom_id", "issuance_basis", "period_start_on", "basis_tag"], name: "idx_uc_classroom_basis_period_tag"
    t.index ["classroom_id"], name: "index_user_coupons_on_classroom_id"
    t.index ["coupon_template_id"], name: "index_user_coupons_on_coupon_template_id"
    t.index ["issued_at"], name: "index_user_coupons_on_issued_at"
    t.index ["issued_by_id"], name: "index_user_coupons_on_issued_by_id"
    t.index ["used_at"], name: "index_user_coupons_on_used_at"
    t.index ["user_id", "classroom_id", "issuance_basis", "basis_tag", "period_start_on"], name: "idx_uc_reward_period_uniqueness", unique: true, where: "((basis_tag)::text = ANY ((ARRAY['weekly_reward'::character varying, 'monthly_reward'::character varying])::text[]))"
    t.index ["user_id", "classroom_id", "period_start_on"], name: "idx_user_coupons_daily_period_uniqueness", unique: true, where: "(((issuance_basis)::text = 'daily'::text) AND (status = 0))"
    t.index ["user_id", "classroom_id", "status", "issued_at"], name: "idx_uc_user_classroom_status_issued_at_desc", order: { issued_at: :desc }
    t.index ["user_id", "issuance_basis", "period_start_on"], name: "idx_uc_user_basis_period"
    t.index ["user_id", "issued_at"], name: "idx_uc_user_issued_at_desc", order: { issued_at: :desc }
    t.index ["user_id", "status", "issued_at"], name: "idx_uc_user_status_issued_at_desc", order: { issued_at: :desc }
    t.index ["user_id", "status"], name: "index_user_coupons_on_user_id_and_status"
    t.index ["user_id"], name: "index_user_coupons_on_user_id"
  end

  create_table "user_messages", force: :cascade do |t|
    t.text "body", null: false
    t.bigint "classroom_id", null: false
    t.datetime "created_at", null: false
    t.bigint "parent_message_id"
    t.datetime "read_at"
    t.bigint "recipient_id", null: false
    t.bigint "sender_id", null: false
    t.datetime "updated_at", null: false
    t.index ["classroom_id", "sender_id", "read_at"], name: "idx_user_messages_classroom_sender_read_at"
    t.index ["classroom_id", "sender_id", "recipient_id", "created_at"], name: "idx_user_messages_on_conversation"
    t.index ["classroom_id"], name: "index_user_messages_on_classroom_id"
    t.index ["parent_message_id", "created_at"], name: "index_user_messages_on_parent_message_id_and_created_at"
    t.index ["parent_message_id"], name: "index_user_messages_on_parent_message_id"
    t.index ["recipient_id", "created_at"], name: "index_user_messages_on_recipient_id_and_created_at"
    t.index ["recipient_id"], name: "index_user_messages_on_recipient_id"
    t.index ["sender_id"], name: "index_user_messages_on_sender_id"
  end

  create_table "users", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "avatar_key"
    t.datetime "created_at", null: false
    t.string "email"
    t.string "encrypted_password", default: "", null: false
    t.string "gender"
    t.string "name"
    t.integer "points", default: 0
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.string "role", default: "student", null: false
    t.string "student_pin_digest"
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["role", "active"], name: "index_users_on_role_and_active"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "classroom_memberships", "classrooms", on_delete: :cascade
  add_foreign_key "classroom_memberships", "users", on_delete: :cascade
  add_foreign_key "classrooms", "schools"
  add_foreign_key "compliment_presets", "users"
  add_foreign_key "compliment_reward_selections", "classrooms"
  add_foreign_key "compliments", "classrooms"
  add_foreign_key "compliments", "compliment_presets"
  add_foreign_key "compliments", "users", column: "giver_id"
  add_foreign_key "compliments", "users", column: "receiver_id"
  add_foreign_key "coupon_events", "classrooms"
  add_foreign_key "coupon_events", "coupon_templates"
  add_foreign_key "coupon_events", "user_coupons"
  add_foreign_key "coupon_events", "users", column: "actor_id"
  add_foreign_key "coupon_templates", "coupon_templates", column: "source_template_id", on_delete: :nullify
  add_foreign_key "coupon_templates", "users", column: "created_by_id"
  add_foreign_key "coupon_use_requests", "classrooms"
  add_foreign_key "coupon_use_requests", "user_coupons"
  add_foreign_key "coupon_use_requests", "users", column: "requested_by_id"
  add_foreign_key "coupon_use_requests", "users", column: "resolved_by_id"
  add_foreign_key "coupon_use_requests", "users", column: "student_id"
  add_foreign_key "school_closures", "schools"
  add_foreign_key "school_memberships", "schools"
  add_foreign_key "school_memberships", "users", on_delete: :cascade
  add_foreign_key "student_activity_notes", "classrooms"
  add_foreign_key "student_activity_notes", "users", column: "author_id"
  add_foreign_key "student_activity_notes", "users", column: "student_id"
  add_foreign_key "user_coupons", "classrooms"
  add_foreign_key "user_coupons", "coupon_templates"
  add_foreign_key "user_coupons", "users"
  add_foreign_key "user_coupons", "users", column: "issued_by_id", on_delete: :nullify
  add_foreign_key "user_messages", "classrooms"
  add_foreign_key "user_messages", "user_messages", column: "parent_message_id"
  add_foreign_key "user_messages", "users", column: "recipient_id"
  add_foreign_key "user_messages", "users", column: "sender_id"
end
