module ComplimentRewards
  class Card
    attr_reader :classroom, :period, :period_start_on, :selection

    def initialize(classroom:, period:, period_start_on:, selection: nil)
      @classroom = classroom
      @period = period
      @period_start_on = period_start_on
      @selection = selection
    end

    def selected_students
      @selected_students ||= User.where(id: selection.selected_student_ids).with_attached_avatar.order(:id).to_a
    end

    def issued_student_ids
      @issued_student_ids ||= selection.issued_student_ids
    end

    def active_student_ids
      @active_student_ids ||= classroom.students.where(id: selection.selected_student_ids).pluck(:id)
    end
  end
end
