require "rails_helper"

RSpec.describe "Classroom compliment feedback", type: :system do
  include ActionView::RecordIdentifier
  include Warden::Test::Helpers

  let(:classroom) { create(:classroom) }
  let(:teacher) { create(:user, :teacher) }
  let(:student) { create(:user, :student) }
  let(:other_student) { create(:user, :student) }
  let(:third_student) { create(:user, :student) }
  let(:sound_toggle) { 'button[role="switch"][data-compliment-feedback-target="soundToggle"]' }
  let(:audio) { 'audio[data-compliment-feedback-target="audio"]' }

  before do
    driven_by :selenium, using: :headless_chrome
    create(:classroom_membership, classroom: classroom, user: teacher, role: "teacher")
    create(:classroom_membership, classroom: classroom, user: student)
    create(:classroom_membership, classroom: classroom, user: other_student)
    create(:classroom_membership, classroom: classroom, user: third_student)
    login_as teacher, scope: :user
  end

  after { Warden.test_reset! }

  it "shows feedback for the successful student and applies sound settings after Turbo navigation" do
    preset = create(:compliment_preset, user: teacher)
    visit classroom_path(classroom)
    expect(page).to have_no_css(sound_toggle)
    page.execute_script("localStorage.removeItem('suksuk-praise:compliment-sound')")

    click_page_link("classrooms.actions.settings", edit_classroom_path(classroom))
    expect(page).to have_css(%(#{sound_toggle}[aria-checked="true"]), text: I18n.t("classrooms.show.compliment_sound_on"))
    expect(page).to have_no_css(audio, visible: :all)
    click_page_link("classrooms.edit.back_to_classroom", classroom_path(classroom))
    observe_feedback

    within(student_card(student)) { click_button I18n.t("ui.buttons.compliment") }

    expect(page).to have_css(%(#{student_card(student)}[data-observed-increment="+1"]))
    expect(page).to have_no_css("#{student_card(other_student)}[data-observed-increment]")
    expect(page).to have_css(%(#{audio}[data-play-attempts="1"]), visible: :all)
    expect(page).to have_no_css(".compliment-feedback-increment", visible: :all)
    expect(page).to have_css("##{dom_target(classroom, student, :today_compliment_count)}", text: "칭찬 1")

    click_page_link("classrooms.actions.settings", edit_classroom_path(classroom))
    find(sound_toggle).click
    expect(page).to have_css(%(#{sound_toggle}[aria-checked="false"]), text: I18n.t("classrooms.show.compliment_sound_off"))
    expect(page.evaluate_script("localStorage.getItem('suksuk-praise:compliment-sound')")).to eq("off")
    click_page_link("classrooms.edit.back_to_classroom", classroom_path(classroom))
    observe_feedback

    expect(page).to have_no_css(sound_toggle)
    within(student_card(other_student)) { click_link I18n.t("ui.buttons.custom_compliment") }
    within(find("[role='dialog']")) { click_button preset.title }

    expect(page).to have_css(%(#{student_card(other_student)}[data-observed-increment="+1"]))
    expect(page).to have_no_css("#{student_card(student)}[data-observed-increment]")
    expect(page).to have_css(%(#{audio}[data-play-attempts="0"]), visible: :all)
    expect(page).to have_no_css(".compliment-feedback-increment", visible: :all)
    expect(page).to have_css("##{dom_target(classroom, other_student, :today_compliment_count)}", text: "칭찬 1")

    click_page_link("classrooms.actions.settings", edit_classroom_path(classroom))
    expect(page).to have_css(%(#{sound_toggle}[aria-checked="false"]), text: I18n.t("classrooms.show.compliment_sound_off"))
    find(sound_toggle).send_keys(:space)
    expect(page).to have_css(%(#{sound_toggle}[aria-checked="true"]), text: I18n.t("classrooms.show.compliment_sound_on"))
    expect(page.evaluate_script("localStorage.getItem('suksuk-praise:compliment-sound')")).to eq("on")
    click_page_link("classrooms.edit.back_to_classroom", classroom_path(classroom))
    observe_feedback

    within(student_card(third_student)) { click_button I18n.t("ui.buttons.compliment") }
    expect(page).to have_css(%(#{student_card(third_student)}[data-observed-increment="+1"]))
    expect(page).to have_css(%(#{audio}[data-play-attempts="1"]), visible: :all)
    expect(page).to have_css("##{dom_target(classroom, third_student, :today_compliment_count)}", text: "칭찬 1")
  end

  def click_page_link(label, path)
    click_link I18n.t(label)
    expect(page).to have_current_path(path)
    expect(page).to have_no_css("html[data-turbo-preview]", visible: :all)
  end

  def student_card(user)
    %([data-student-card][data-student-id="#{user.id}"])
  end

  def observe_feedback
    page.execute_script(<<~JS, find(audio, visible: :all))
      const audio = arguments[0]
      audio.dataset.playAttempts = "0"
      audio.play = () => {
        audio.dataset.playAttempts = String(Number(audio.dataset.playAttempts) + 1)
        return Promise.reject(new DOMException("Playback blocked", "NotAllowedError"))
      }

      new MutationObserver((records) => {
        for (const { addedNodes } of records) {
          for (const node of addedNodes) {
            if (!node.matches?.(".compliment-feedback-increment")) continue
            node.closest("[data-student-card]").dataset.observedIncrement = node.textContent
          }
        }
      }).observe(document.body, { childList: true, subtree: true })
    JS
  end
end
