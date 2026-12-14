require "rails_helper"

RSpec.describe "Classroom member modals", type: :system do
  include Warden::Test::Helpers

  let(:classroom) { create(:classroom) }
  let(:teacher) { create(:user, :teacher) }

  before do
    driven_by :selenium, using: :headless_chrome
    create(:classroom_membership, classroom: classroom, user: teacher, role: "teacher")
    login_as teacher, scope: :user
  end

  after { Warden.test_reset! }

  it "keeps roster edits after a duplicate number and closes the modal after saving the correction" do
    student = create(:user, :student, name: "첫 학생", gender: "boy", avatar_key: "boy01")
    second_student = create(:user, :student, name: "둘째 학생", gender: "girl", avatar_key: "girl01")
    first = create(:classroom_membership, classroom: classroom, user: student, student_number: 1)
    second = create(:classroom_membership, classroom: classroom, user: second_student, student_number: 2)
    open_label = I18n.t("students.members.actions.edit_names")
    submit_label = I18n.t("students.members.update_names.submit")
    duplicate_error = I18n.t("students.members.update_names.duplicate_student_number", number: 2)
    edited_name = "이름을 바꾼 학생"

    visit classroom_members_path(classroom)
    click_link open_label

    within "#student_names_form" do
      fill_in "student_number_#{first.id}", with: 2
      fill_in "student_name_#{first.id}", with: edited_name
      click_button submit_label
    end

    within find("#student_names_form", text: duplicate_error) do
      expect(page).to have_css("#student-roster-errors-#{first.id}", text: duplicate_error)
      expect(page).to have_css("#student-roster-errors-#{second.id}", text: duplicate_error)
      expect(page).to have_field("student_number_#{first.id}", with: "2")
      expect(page).to have_field("student_name_#{first.id}", with: edited_name)
      expect(first.reload.student_number).to eq(1)
      expect(second.reload.student_number).to eq(2)
      expect(student.reload.name).to eq("첫 학생")

      fill_in "student_number_#{first.id}", with: 3
      click_button submit_label
    end

    saved_row = "#member_row_classroom_membership_#{first.id}"
    expect(page).to have_css(saved_row, text: edited_name)
    expect(page).to have_css("#{saved_row} [data-student-number]",
      text: I18n.t("students.roster.student_number_value", number: 3))
    expect(page).to have_no_css("turbo-frame#modal [role='dialog']", visible: :all)
    expect(page).to have_css("turbo-frame#modal", count: 1, visible: :all)
    expect(page).to have_no_text(duplicate_error)
    expect(first.reload.student_number).to eq(3)
    expect(student.reload.name).to eq(edited_name)

    click_link open_label
    within "#student_names_form" do
      expect(page).to have_field("student_number_#{first.id}", with: "3")
      expect(page).to have_field("student_name_#{first.id}", with: edited_name)
      expect(page).to have_field("student_number_#{second.id}", with: "2")
      expect(page).to have_no_css("#student-roster-errors-#{first.id}, #student-roster-errors-#{second.id}")
    end
  end

  it "keeps the PIN reset modal open after a blank submission and closes it after saving the PIN" do
    student = create(:user, :student, student_pin: "1234")
    create(:classroom_membership, classroom: classroom, user: student)
    submit_label = I18n.t("students.members.pin_reset.submit")
    confirmation = I18n.t("students.members.pin_reset.confirm")
    blank_error = I18n.t("students.members.pin_reset.blank")

    visit classroom_members_path(classroom)
    click_link I18n.t("students.members.pin_reset.button")
    accept_confirm(confirmation) { click_button submit_label }

    within find("turbo-frame#modal [role='dialog']", text: blank_error) do
      expect(page).to have_field("student_pin", with: "")
      expect(student.reload.authenticate_student_pin("1234")).to be_truthy

      fill_in "student_pin", with: "4321"
      accept_confirm(confirmation) { click_button submit_label }
    end

    expect(page).to have_css("#flash", text: I18n.t("students.members.pin_reset.success", count: 1))
    expect(page).to have_no_css("turbo-frame#modal [role='dialog']", visible: :all)
    expect(page).to have_no_text(blank_error)
    expect(student.reload.authenticate_student_pin("4321")).to be_truthy
  end
end
