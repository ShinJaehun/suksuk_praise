require "rails_helper"

RSpec.describe "Bulk student registration", type: :system do
  include Warden::Test::Helpers

  let(:classroom) { create(:classroom) }
  let(:teacher) { create(:user, :teacher) }

  before do
    driven_by :selenium, using: :headless_chrome
    create(:classroom_membership, classroom: classroom, user: teacher, role: "teacher")
    login_as teacher, scope: :user
  end

  after { Warden.test_reset! }

  it "numbers added rows after both the active roster and the current draft" do
    create(:classroom_membership, classroom: classroom, user: create(:user, :student), student_number: 12)

    open_preview(2)
    fill_in "students_0_student_number", with: 2
    fill_in "students_1_student_number", with: 3

    click_button I18n.t("students.bulk_create.actions.add_row")
    number_fields = all("#bulk-student-draft-list input[type='number']", count: 3)
    expect(number_fields.map(&:value)).to eq(%w[2 3 13])

    fill_in "students_0_student_number", with: 40
    click_button I18n.t("students.bulk_create.actions.add_row")
    number_fields = all("#bulk-student-draft-list input[type='number']", count: 4)
    expect(number_fields.map(&:value)).to eq(%w[40 3 13 41])
  end

  it "avoids active, inactive and draft avatars before reusing a key and updates only the selected row" do
    girl_keys = User.avatar_keys_for("girl")
    unused_keys = girl_keys.last(2)
    (girl_keys - unused_keys).each_with_index do |key, index|
      student = create(:user, :student, gender: "girl", avatar_key: key)
      create(:classroom_membership, classroom: classroom, user: student, status: index.zero? ? "active" : "inactive")
    end
    existing_avatars = classroom.users.student.pluck(:id, :avatar_key).to_h

    open_preview(3)
    select_gender(0, "girl")
    first_avatar = draft_avatar_key(0)
    expect(unused_keys).to include(first_avatar)

    select_gender(1, "girl")
    second_avatar = draft_avatar_key(1)
    expect(second_avatar).to eq((unused_keys - [ first_avatar ]).sole)
    expect(draft_avatar_key(0)).to eq(first_avatar)

    select_gender(2, "girl")
    third_avatar = draft_avatar_key(2)
    expect(girl_keys).to include(third_avatar)
    expect([ draft_avatar_key(0), draft_avatar_key(1) ]).to eq([ first_avatar, second_avatar ])

    select_gender(0, "boy")
    boy_avatar = draft_avatar_key(0)
    expect(User.avatar_keys_for("boy")).to include(boy_avatar)
    expect(find("#bulk_student_draft_0 img", visible: true)[:src]).to include("avatars/#{boy_avatar}")
    expect([ draft_avatar_key(1), draft_avatar_key(2) ]).to eq([ second_avatar, third_avatar ])

    fill_in "students_0_name", with: "첫 학생"
    fill_in "students_1_name", with: "둘째 학생"
    fill_in "students_2_name", with: "셋째 학생"
    click_button I18n.t("ui.buttons.bulk_create_students")

    expect(page).to have_css("#student-management [data-student-membership-row]", text: "셋째 학생")
    expect(classroom.users.student.where(id: existing_avatars.keys).pluck(:id, :avatar_key).to_h).to eq(existing_avatars)
    expect(classroom.students.where(name: [ "첫 학생", "둘째 학생", "셋째 학생" ]).pluck(:name, :avatar_key).to_h)
      .to eq("첫 학생" => boy_avatar, "둘째 학생" => second_avatar, "셋째 학생" => third_avatar)
  end

  it "keeps the draft after a duplicate number and closes the modal after registering the corrected rows" do
    student_count = User.student.count
    submit_label = I18n.t("ui.buttons.bulk_create_students")
    duplicate_error = I18n.t("students.bulk_create.errors.student_number_duplicate_in_draft", number: 1)

    open_preview(2)
    fill_in "students_0_name", with: "첫 학생"
    fill_in "students_1_name", with: "둘째 학생"
    select_gender(0, "boy")
    select_gender(1, "girl")
    fill_in "students_1_student_number", with: 1
    click_button submit_label

    within find("#bulk-student-preview-form", text: duplicate_error) do
      expect(page).to have_css("#student-draft-errors-0", text: duplicate_error)
      expect(page).to have_css("#student-draft-errors-1", text: duplicate_error)
      expect(page).to have_field("students_1_student_number", with: "1")
      expect(page).to have_field("students_0_name", with: "첫 학생")
      expect(page).to have_field("students_1_name", with: "둘째 학생")
      expect(User.student.count).to eq(student_count)
      expect(classroom.classroom_memberships.student).to be_empty

      fill_in "students_1_student_number", with: 2
      click_button submit_label
    end

    expect(page).to have_css("#student-management [data-student-membership-row]", text: "첫 학생")
    expect(page).to have_css("#student-management [data-student-membership-row]", text: "둘째 학생")
    expect(page).to have_no_css("turbo-frame#modal [role='dialog']", visible: :all)
    expect(page).to have_no_text(duplicate_error)
    expect(classroom.classroom_memberships.student.joins(:user).pluck("users.name", :student_number).to_h)
      .to eq("첫 학생" => 1, "둘째 학생" => 2)
  end

  def open_preview(student_count)
    visit classroom_members_path(classroom)
    click_link I18n.t("ui.buttons.bulk_create_students")

    within "turbo-frame#modal" do
      fill_in "student_count", with: student_count
      fill_in "student_pin", with: "2468"
      click_button I18n.t("students.bulk_create.actions.preview")
    end

    expect(page).to have_css("#bulk-student-preview-form")
  end

  def select_gender(row_index, gender)
    find("label[for='students_#{row_index}_gender_#{gender}']").click
  end

  def draft_avatar_key(row_index)
    find("#bulk_student_draft_#{row_index} input[data-bulk-student-draft-target='avatarKey']", visible: :all).value
  end
end
