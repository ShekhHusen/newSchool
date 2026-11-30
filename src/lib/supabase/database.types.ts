export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "14.18"
  }
  public: {
    Tables: {
      provinces: {
        Row: {
          id: number
          name: string
        }
        Insert: { [_ in never]: never }
        Update: { [_ in never]: never }
        Relationships: []
      }
      districts: {
        Row: {
          id: number
          province_id: number
          name: string
        }
        Insert: { [_ in never]: never }
        Update: { [_ in never]: never }
        Relationships: []
      }
      municipalities: {
        Row: {
          id: number
          district_id: number
          name: string
          kind: "metropolitan" | "sub_metropolitan" | "municipality" | "rural_municipality"
        }
        Insert: { [_ in never]: never }
        Update: { [_ in never]: never }
        Relationships: []
      }
      classes: {
        Row: {
          id: string
          school_id: string
          name: string
          display_order: number
          class_group: string | null
          archived_at: string | null
          created_at: string
          created_by: string | null
          updated_at: string
          updated_by: string | null
        }
        Insert: { [_ in never]: never }
        Update: { [_ in never]: never }
        Relationships: []
      }
      sections: {
        Row: {
          id: string
          school_id: string
          class_id: string
          name: string
          archived_at: string | null
          created_at: string
          created_by: string | null
          updated_at: string
          updated_by: string | null
        }
        Insert: { [_ in never]: never }
        Update: { [_ in never]: never }
        Relationships: []
      }
      subjects: {
        Row: {
          id: string
          school_id: string
          name: string
          code: string
          subject_type: string | null
          is_language: boolean | null
          exam_type: string | null
          theory_full_marks: number | null
          theory_pass_marks: number | null
          practical_full_marks: number | null
          practical_pass_marks: number | null
          credit_hours_theory: number | null
          credit_hours_practical: number | null
          archived_at: string | null
          created_at: string
          created_by: string | null
          updated_at: string
          updated_by: string | null
        }
        Insert: { [_ in never]: never }
        Update: { [_ in never]: never }
        Relationships: []
      }
      class_subjects: {
        Row: {
          id: string
          school_id: string
          class_id: string
          subject_id: string
          teacher_employee_id: string | null
          periods_per_week: number | null
          is_optional: boolean | null
          theory_full_marks: number | null
          theory_pass_marks: number | null
          practical_full_marks: number | null
          practical_pass_marks: number | null
          credit_hours_theory: number | null
          credit_hours_practical: number | null
          created_at: string
          created_by: string | null
          updated_at: string
          updated_by: string | null
        }
        Insert: { [_ in never]: never }
        Update: { [_ in never]: never }
        Relationships: []
      }
      class_teachers: {
        Row: {
          id: string
          school_id: string
          academic_year_id: string
          class_id: string
          section_id: string
          teacher_employee_id: string
          created_at: string
          created_by: string | null
          updated_at: string
          updated_by: string | null
        }
        Insert: { [_ in never]: never }
        Update: { [_ in never]: never }
        Relationships: []
      }
      schools: {
        Row: {
          id: string
          name: string
          address: string | null
          registration_no: string | null
          phone: string | null
          email: string | null
          website: string | null
          principal_name: string | null
          principal_designation: string | null
          school_code: string | null
          established_year: string | null
          logo_path: string | null
          stamp_path: string | null
          signature_path: string | null
          created_at: string
          created_by: string | null
          updated_at: string
          updated_by: string | null
        }
        Insert: {
          id?: string
          name?: string
          address?: string | null
          registration_no?: string | null
          phone?: string | null
          email?: string | null
          website?: string | null
          principal_name?: string | null
          principal_designation?: string | null
          school_code?: string | null
          logo_path?: string | null
          stamp_path?: string | null
          signature_path?: string | null
        }
        Update: {
          name?: string
          address?: string | null
          registration_no?: string | null
          phone?: string | null
          email?: string | null
          website?: string | null
          principal_name?: string | null
          principal_designation?: string | null
          school_code?: string | null
          logo_path?: string | null
          stamp_path?: string | null
          signature_path?: string | null
        }
        Relationships: []
      }
      school_settings: {
        Row: {
          id: string
          school_id: string
          key: string
          value: Json
          effective_from: string
          changed_by: string | null
          changed_at: string
          created_at: string
          updated_at: string
        }
        Insert: {
          school_id: string
          key: string
          value: Json
          effective_from: string
        }
        Update: {
          value?: Json
        }
        Relationships: []
      }
      fiscal_years: {
        Row: {
          id: string
          school_id: string
          label_bs: string
          start_date: string
          end_date: string
          status: Database["public"]["Enums"]["year_status"]
          created_at: string
          created_by: string | null
          updated_at: string
        }
        Insert: {
          id?: string
          school_id: string
          label_bs: string
          start_date: string
          end_date: string
          status?: Database["public"]["Enums"]["year_status"]
        }
        Update: {
          label_bs?: string
          status?: Database["public"]["Enums"]["year_status"]
        }
        Relationships: []
      }
      academic_years: {
        Row: {
          id: string
          school_id: string
          label_bs: string
          start_date: string
          end_date: string
          status: Database["public"]["Enums"]["year_status"]
          created_at: string
          created_by: string | null
          updated_at: string
        }
        Insert: {
          id?: string
          school_id: string
          label_bs: string
          start_date: string
          end_date: string
          status?: Database["public"]["Enums"]["year_status"]
        }
        Update: {
          label_bs?: string
          status?: Database["public"]["Enums"]["year_status"]
        }
        Relationships: []
      }
      employees: {
        Row: {
          id: string
          school_id: string
          code: string
          full_name: string
          employment_type: "permanent" | "contract" | "part_time" | "daily_wage"
          designation: string
          phone: string | null
          joined_on: string
          status: Database["public"]["Enums"]["user_status"]
          status_reason: string | null
          status_date: string | null
          photo_path: string | null
          date_of_birth: string | null
          gender: string | null
          email: string | null
          qualification: string | null
          pan_or_citizenship_no: string | null
          bank_name: string | null
          bank_account_no: string | null
          bank_account_name: string | null
          ssf_pf_no: string | null
          emergency_contact_name: string | null
          emergency_contact_phone: string | null
          emergency_contact_relation: string | null
          province_id: number | null
          district_id: number | null
          municipality_id: number | null
          ward_no: number | null
          tole: string | null
          created_at: string
          created_by: string | null
          updated_at: string
          updated_by: string | null
          deleted_at: string | null
        }
        Insert: { [_ in never]: never }
        Update: { [_ in never]: never }
        Relationships: []
      }
      profiles: {
        Row: {
          user_id: string
          school_id: string
          full_name: string
          username: string
          email: string | null
          phone: string | null
          employee_id: string | null
          status: Database["public"]["Enums"]["user_status"]
          must_change_password: boolean
          two_factor_required: boolean
          password_changed_at: string | null
          created_at: string
          created_by: string | null
          updated_at: string
        }
        Insert: {
          user_id: string
          school_id: string
          full_name: string
          username: string
          email?: string | null
          phone?: string | null
          employee_id?: string | null
          status?: Database["public"]["Enums"]["user_status"]
          must_change_password?: boolean
          two_factor_required?: boolean
          password_changed_at?: string | null
          created_at?: string
          created_by?: string | null
          updated_at?: string
        }
        Update: {
          full_name?: string
          email?: string | null
          phone?: string | null
          status?: Database["public"]["Enums"]["user_status"]
          must_change_password?: boolean
          two_factor_required?: boolean
          password_changed_at?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      form_field_settings: {
        Row: {
          id: string
          school_id: string
          screen: string
          field_key: string
          enabled: boolean
          required: boolean
          created_at: string
          created_by: string | null
          updated_at: string
          updated_by: string | null
        }
        Insert: {
          id?: string
          school_id: string
          screen: string
          field_key: string
          enabled?: boolean
          required?: boolean
          created_at?: string
          created_by?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          id?: string
          school_id?: string
          screen?: string
          field_key?: string
          enabled?: boolean
          required?: boolean
          created_at?: string
          created_by?: string | null
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: []
      }
      dev_demo_contacts: {
        Row: {
          id: string
          school_id: string
          name: string
          phone: string | null
          email: string | null
          note: string | null
          created_at: string
          created_by: string | null
          updated_at: string
          deleted_at: string | null
        }
        Insert: {
          id?: string
          school_id: string
          name: string
          phone?: string | null
          email?: string | null
          note?: string | null
          created_at?: string
          created_by?: string | null
          updated_at?: string
          deleted_at?: string | null
        }
        Update: {
          id?: string
          school_id?: string
          name?: string
          phone?: string | null
          email?: string | null
          note?: string | null
          created_at?: string
          created_by?: string | null
          updated_at?: string
          deleted_at?: string | null
        }
        Relationships: []
      }
      audit_logs: {
        Row: {
          id: number
          school_id: string
          user_id: string | null
          action: string
          table_name: string
          record_id: string | null
          before: Json | null
          after: Json | null
          at: string
          ip: string | null
        }
        Insert: {
          id?: never
          school_id: string
          user_id?: string | null
          action: string
          table_name: string
          record_id?: string | null
          before?: Json | null
          after?: Json | null
          at?: string
          ip?: string | null
        }
        Update: {
          [_ in never]: never
        }
        Relationships: []
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      dev_demo_entries: {
        Args: {
          p_after_date?: string
          p_after_id?: number
          p_from: string
          p_limit?: number
          p_offset?: number
          p_q?: string
          p_to: string
        }
        Returns: Json
      }
      health_check: { Args: never; Returns: string }
      auth_school_id: { Args: never; Returns: string }
      has_role: { Args: { p_role: Database["public"]["Enums"]["app_role"] }; Returns: boolean }
      get_me: { Args: never; Returns: Json }
      login_school_name: { Args: never; Returns: string }
      auth_resolve_login: {
        Args: { p_identifier: string }
        Returns: {
          user_id: string
          login_email: string
          has_real_email: boolean
          is_active: boolean
        }[]
      }
      auth_login_gate: {
        Args: {
          p_key: string
          p_ip: string
          p_window_minutes?: number
          p_max_failures?: number
          p_known_place_days?: number
          p_max_gap_seconds?: number
        }
        Returns: Json
      }
      auth_login_record: {
        Args: {
          p_key: string
          p_user_id: string | null
          p_ip: string
          p_success: boolean
          p_blocked?: boolean
          p_max_failures?: number
          p_window_minutes?: number
          p_lock_minutes?: number
          p_known_place_failures?: number
          p_known_place_days?: number
          p_throttled?: boolean
        }
        Returns: Json
      }
      audit_retention_purge: {
        Args: { p_school?: string | null; p_sign_in_years?: number; p_health_read_years?: number }
        Returns: Json
      }
      portal_housekeeping: {
        Args: { p_school?: string | null; p_attempt_days?: number; p_keep_hours?: number }
        Returns: Json
      }
      login_housekeeping: {
        Args: { p_school?: string | null; p_attempt_days?: number; p_lock_keep_hours?: number }
        Returns: Json
      }
      auth_forgot_password_allow: {
        Args: {
          p_key: string
          p_user_id: string | null
          p_ip: string
          p_max_per_key?: number
          p_max_per_ip?: number
          p_window_minutes?: number
        }
        Returns: boolean
      }
      complete_password_change: { Args: { p_user_id: string; p_ip?: string }; Returns: undefined }
      start_password_reset: { Args: { p_user_id: string; p_ip?: string }; Returns: undefined }
      account_create: {
        Args: {
          p_actor: string
          p_user_id: string
          p_username: string
          p_full_name: string
          p_email: string | null
          p_phone: string | null
          p_roles: Database["public"]["Enums"]["app_role"][]
          p_ip?: string
        }
        Returns: undefined
      }
      account_update: {
        Args: {
          p_actor: string
          p_user_id: string
          p_full_name: string
          p_email: string | null
          p_phone: string | null
          p_roles: Database["public"]["Enums"]["app_role"][]
          p_ip?: string
        }
        Returns: undefined
      }
      account_set_status: {
        Args: {
          p_actor: string
          p_user_id: string
          p_status: Database["public"]["Enums"]["user_status"]
          p_ip?: string
        }
        Returns: undefined
      }
      account_mark_password_reset: {
        Args: { p_actor: string; p_user_id: string; p_ip?: string }
        Returns: undefined
      }
      account_unlock: {
        Args: { p_actor: string; p_user_id: string; p_ip?: string }
        Returns: boolean
      }
      account_mark_mfa_reset: {
        Args: { p_actor: string; p_user_id: string; p_ip?: string }
        Returns: undefined
      }
      list_accounts: {
        Args: {
          p_q?: string | null
          p_status?: Database["public"]["Enums"]["user_status"] | null
          p_limit?: number
          p_offset?: number
        }
        Returns: Json
      }
      active_owner_count: { Args: never; Returns: number | null }
      list_audit_logs: {
        Args: {
          p_from: string
          p_to: string
          p_user?: string | null
          p_action?: string | null
          p_table?: string | null
          p_q?: string | null
          p_limit?: number
          p_after_at?: string | null
          p_after_id?: number | null
        }
        Returns: Json
      }
      audit_filter_options: { Args: never; Returns: Json }
      list_employees: {
        Args: {
          p_q?: string | null
          p_status?: Database["public"]["Enums"]["user_status"] | null
          p_type?: "permanent" | "contract" | "part_time" | "daily_wage" | null
          p_limit?: number
          p_offset?: number
        }
        Returns: Json
      }
      employee_next_code: { Args: never; Returns: string }
      employee_save: {
        Args: { p_actor: string; p_id: string; p_values: Json; p_ip?: string }
        Returns: string
      }
      employee_set_status: {
        Args: {
          p_actor: string
          p_id: string
          p_status: Database["public"]["Enums"]["user_status"]
          p_reason: string
          p_date: string
          p_ip?: string
        }
        Returns: undefined
      }
      employee_link_login: {
        Args: { p_actor: string; p_id: string; p_user_id: string; p_ip?: string }
        Returns: undefined
      }
      employee_delete: { Args: { p_actor: string; p_id: string; p_ip?: string }; Returns: undefined }
      class_detail: { Args: { p_class_id: string }; Returns: Json }
      employee_private_fields: { Args: { p_employee_id: string }; Returns: Json }
      subjects_taught: { Args: { p_employee_id: string }; Returns: Json }
      employee_lookup: { Args: { p_q?: string | null }; Returns: Json }
      is_class_teacher: { Args: { p_class_id: string; p_section_id: string | null }; Returns: boolean }
      teaches_subject: { Args: { p_subject_id: string; p_class_id: string }; Returns: boolean }
      academic_save: {
        Args: { p_actor: string; p_kind: string; p_id: string; p_values: Json; p_ip?: string }
        Returns: string
      }
      academic_archive: {
        Args: { p_actor: string; p_kind: string; p_id: string; p_archived: boolean; p_ip?: string }
        Returns: undefined
      }
      academic_delete: {
        Args: { p_actor: string; p_kind: string; p_id: string; p_ip?: string }
        Returns: undefined
      }
      class_teacher_set: {
        Args: { p_actor: string; p_section_id: string; p_teacher_employee_id: string; p_ip?: string }
        Returns: undefined
      }
      my_settings: { Args: { p_on?: string | null }; Returns: Json }
      grading_config: { Args: never; Returns: Json }
      grading_save: {
        Args: { p_actor: string; p_settings: Json | null; p_bands: Json | null; p_ip?: string }
        Returns: undefined
      }
      grading_reset_bands: { Args: { p_actor: string; p_ip?: string }; Returns: undefined }
      symbol_pattern_save: {
        Args: { p_actor: string; p_pattern: Json; p_ip?: string }
        Returns: undefined
      }
      exam_save: {
        Args: { p_actor: string; p_id: string | null; p_values: Json; p_ip?: string }
        Returns: string
      }
      exam_delete: { Args: { p_actor: string; p_exam_id: string; p_ip?: string }; Returns: undefined }
      exam_subject_save: {
        Args: {
          p_actor: string
          p_exam_subject_id: string
          p_credit_hours: number | null
          p_paper_date: string | null
          p_components: Json
          p_ip?: string
        }
        Returns: undefined
      }
      exam_sync_subjects: {
        Args: { p_actor: string; p_exam_id: string; p_ip?: string }
        Returns: number
      }
      exam_subject_remove: {
        Args: { p_actor: string; p_exam_subject_id: string; p_ip?: string }
        Returns: undefined
      }
      list_exams: {
        Args: {
          p_year?: string | null
          p_class?: string | null
          p_kind?: string | null
          p_offset?: number
          p_limit?: number
        }
        Returns: Json
      }
      exam_detail: { Args: { p_exam_id: string }; Returns: Json }
      year_end_reminder: { Args: never; Returns: Json }
      new_year_preview: { Args: { p_from: string; p_to: string; p_sections: string[] }; Returns: Json }
      new_year_copy: {
        Args: { p_actor: string; p_from: string; p_to: string; p_sections: string[]; p_ip?: string }
        Returns: Json
      }
      new_year_holiday_drafts: { Args: { p_to: string; p_offset?: number; p_limit?: number }; Returns: Json }
      new_year_holiday_confirm: { Args: { p_actor: string; p_event: string; p_ip?: string }; Returns: undefined }
      year_end_preview: { Args: { p_fy: string; p_offset?: number; p_limit?: number }; Returns: Json }
      promotion_override_set: {
        Args: {
          p_actor: string
          p_year: string
          p_student: string
          p_action: string | null
          p_to_class: string | null
          p_reason: string | null
          p_ip?: string
        }
        Returns: undefined
      }
      year_end_close: {
        Args: { p_actor: string; p_fy: string; p_confirm: string; p_reason: string; p_ip?: string }
        Returns: string
      }
      routine_save: {
        Args: { p_actor: string; p_id: string | null; p_values: Json; p_confirm_clash?: boolean; p_ip?: string }
        Returns: Json
      }
      routine_delete: { Args: { p_actor: string; p_id: string; p_ip?: string }; Returns: undefined }
      routine_check: { Args: { p_id: string | null; p_values: Json }; Returns: Json }
      routine_grid: { Args: { p_year: string; p_class: string; p_section?: string | null }; Returns: Json }
      result_attendance_sheet: {
        Args: { p_year: string; p_section: string; p_exam?: string | null; p_offset?: number; p_limit?: number }
        Returns: Json
      }
      routine_teacher_week: { Args: { p_year: string; p_teacher?: string | null }; Returns: Json }
      routine_bells: { Args: never; Returns: Json }
      routine_bells_save: { Args: { p_actor: string; p_bells: Json; p_ip?: string }; Returns: Json }
      certificate_issue_character: {
        Args: { p_actor: string; p_student: string; p_issued_on: string; p_fields?: Json; p_ip?: string }
        Returns: string
      }
      certificate_issue_tc: {
        Args: {
          p_actor: string
          p_student: string
          p_issued_on: string
          p_date_of_leaving: string
          p_reason: string
          p_confirm: string
          p_fields?: Json
          p_issue_anyway?: boolean
          p_ip?: string
        }
        Returns: string
      }
      certificate_void: {
        Args: { p_actor: string; p_id: string; p_reason: string; p_ip?: string }
        Returns: undefined
      }
      certificates_register: {
        Args: { p_kind?: string | null; p_q?: string | null; p_offset?: number; p_limit?: number }
        Returns: Json
      }
      certificate_print: { Args: { p_id: string }; Returns: Json }
      tc_dues: { Args: { p_student: string }; Returns: number | null }
      marksheet_print: {
        Args: {
          p_publication: string
          p_section?: string | null
          p_student?: string | null
          p_offset?: number
          p_limit?: number
        }
        Returns: Json
      }
      published_results_list: {
        Args: { p_year?: string | null; p_class?: string | null; p_offset?: number; p_limit?: number }
        Returns: Json
      }
      result_attendance_list: {
        Args: { p_year: string; p_class: string; p_exam?: string | null; p_offset?: number; p_limit?: number }
        Returns: Json
      }
      result_attendance_save: {
        Args: {
          p_actor: string
          p_year: string
          p_class: string
          p_exam: string | null
          p_rows: Json
          p_ip?: string
        }
        Returns: number
      }
      marks_verify: {
        Args: { p_actor: string; p_exam_subject: string; p_section: string | null; p_ip?: string }
        Returns: undefined
      }
      marks_unverify: {
        Args: {
          p_actor: string
          p_exam_subject: string
          p_section: string | null
          p_reason: string
          p_ip?: string
        }
        Returns: undefined
      }
      results_publish_exam: { Args: { p_actor: string; p_exam: string; p_ip?: string }; Returns: string }
      results_publish_year: {
        Args: { p_actor: string; p_year: string; p_class: string; p_ip?: string }
        Returns: string
      }
      results_unpublish: {
        Args: { p_actor: string; p_publication: string; p_reason: string; p_ip?: string }
        Returns: undefined
      }
      exam_results_view: {
        Args: { p_exam: string; p_offset?: number; p_limit?: number }
        Returns: Json
      }
      year_results_view: {
        Args: { p_year: string; p_class: string; p_offset?: number; p_limit?: number }
        Returns: Json
      }
      exam_sheets_list: {
        Args: { p_exam: string; p_offset?: number; p_limit?: number }
        Returns: Json
      }
      marks_save: {
        Args: {
          p_actor: string
          p_batch: string
          p_exam_subject: string
          p_section: string | null
          p_rows: Json
          p_reason?: string | null
          p_ip?: string
          p_device?: string | null
        }
        Returns: Json
      }
      marks_submit: {
        Args: { p_actor: string; p_exam_subject: string; p_section: string | null; p_ip?: string }
        Returns: undefined
      }
      marks_unlock: {
        Args: {
          p_actor: string
          p_exam_subject: string
          p_section: string | null
          p_reason: string
          p_ip?: string
        }
        Returns: undefined
      }
      my_marks_assignments: { Args: { p_offset?: number; p_limit?: number }; Returns: Json }
      marks_sheet: {
        Args: { p_exam_subject: string; p_section?: string | null; p_offset?: number; p_limit?: number }
        Returns: Json
      }
      roll_list: {
        Args: {
          p_year: string
          p_class: string
          p_section?: string | null
          p_offset?: number
          p_limit?: number
        }
        Returns: Json
      }
      roll_set: {
        Args: { p_actor: string; p_year: string; p_student: string; p_roll: number | null; p_ip?: string }
        Returns: undefined
      }
      roll_auto_assign: {
        Args: { p_actor: string; p_year: string; p_class: string; p_section: string | null; p_ip?: string }
        Returns: number
      }
      exam_set_status: {
        Args: { p_actor: string; p_exam: string; p_status: string; p_ip?: string }
        Returns: undefined
      }
      symbols_generate: {
        Args: { p_actor: string; p_exam: string; p_mode: string; p_ip?: string }
        Returns: Json
      }
      symbol_set: {
        Args: {
          p_actor: string
          p_exam: string
          p_student: string
          p_symbol: string
          p_reason?: string | null
          p_ip?: string
        }
        Returns: undefined
      }
      admit_card_instructions_save: {
        Args: { p_actor: string; p_text: string | null; p_ip?: string }
        Returns: undefined
      }
      symbol_list: {
        Args: { p_exam: string; p_section?: string | null; p_offset?: number; p_limit?: number }
        Returns: Json
      }
      admit_cards_print: {
        Args: { p_exam: string; p_section?: string | null; p_offset?: number; p_limit?: number }
        Returns: Json
      }
      exam_subjects_page: {
        Args: { p_exam_id: string; p_offset?: number; p_limit?: number }
        Returns: Json
      }
      class_subject_marks_save: {
        Args: {
          p_actor: string
          p_class_subject_id: string
          p_credit_hours: number | null
          p_components: Json
          p_ip?: string
        }
        Returns: undefined
      }
      login_settings: { Args: never; Returns: Json }
      save_settings: {
        Args: { p_actor: string; p_changes: Json; p_ip?: string }
        Returns: number
      }
      save_school_profile: {
        Args: { p_actor: string; p_values: Json; p_ip?: string }
        Returns: undefined
      }
      rename_year: {
        Args: { p_actor: string; p_kind: string; p_year_id: string; p_label: string; p_ip?: string }
        Returns: undefined
      }
      ensure_years_today: { Args: { p_create_days: number }; Returns: Json }
      save_form_field_settings: {
        Args: { p_user_id: string; p_screen: string; p_rows: Json; p_ip?: string }
        Returns: undefined
      }
      log_auth_event: {
        Args: { p_user_id: string; p_action: string; p_ip?: string }
        Returns: undefined
      }
      // T7.4 two-factor and break-glass
      two_factor_gate: { Args: { p_user_id: string }; Returns: string | null }
      two_factor_attempt: {
        Args: {
          p_user_id: string
          p_ip: string
          p_success: boolean
          p_enrolled?: boolean
          p_max_failures?: number
          p_window_minutes?: number
          p_lock_minutes?: number
        }
        Returns: Json
      }
      break_glass_record: {
        Args: {
          p_username: string
          p_reference: string
          p_reason: string
          p_removed_factors?: number
          p_check_only?: boolean
        }
        Returns: Json
      }
      // T1.8 students
      list_students: {
        Args: {
          p_q?: string | null
          p_class_id?: string | null
          p_section_id?: string | null
          p_status?: Database["public"]["Enums"]["user_status"] | null
          p_limit?: number
          p_offset?: number
        }
        Returns: Json
      }
      get_student: { Args: { p_id: string }; Returns: Json }
      student_private_fields: { Args: { p_student_id: string }; Returns: Json }
      sibling_suggestions: { Args: { p_student: string }; Returns: Json }
      student_lookup: { Args: { p_q?: string | null; p_active_only?: boolean }; Returns: Json }
      student_next_no: { Args: never; Returns: string }
      student_save: {
        Args: { p_actor: string; p_id: string; p_values: Json; p_guardians?: Json; p_ip?: string }
        Returns: string
      }
      student_deactivate: {
        Args: {
          p_actor: string
          p_id: string
          p_reason: "left" | "tc_issued" | "passed_out"
          p_date: string
          p_note?: string
          p_tc_no?: string
          p_ip?: string
        }
        Returns: undefined
      }
      student_readmit: {
        Args: {
          p_actor: string
          p_id: string
          p_date: string
          p_class_id: string
          p_section_id: string
          p_roll_no: number
          p_reason: string
          p_ip?: string
        }
        Returns: undefined
      }
      student_link_sibling: {
        Args: { p_actor: string; p_student: string; p_sibling: string; p_ip?: string }
        Returns: string
      }
      student_import: {
        Args: { p_actor: string; p_rows: Json; p_ip?: string }
        Returns: Json
      }
      employee_import: {
        Args: { p_actor: string; p_rows: Json; p_ip?: string }
        Returns: Json
      }
      import_existing_keys: { Args: { p_kind: string; p_keys: string[] }; Returns: string[] }
      // T1.11 / T1.11b / T1.12 money setup
      money_master_save: {
        Args: { p_actor: string; p_kind: string; p_id: string; p_values: Json; p_ip?: string }
        Returns: string
      }
      money_master_delete: {
        Args: { p_actor: string; p_kind: string; p_id: string; p_ip?: string }
        Returns: undefined
      }
      student_fee_plan: {
        Args: { p_student: string; p_month: number; p_on?: string | null }
        Returns: Json
      }
      number_series_save: {
        Args: { p_actor: string; p_id: string; p_values: Json; p_ip?: string }
        Returns: string
      }
      list_number_series: { Args: never; Returns: Json }
      preview_document_no: { Args: { p_type: string; p_date?: string | null }; Returns: string }
      student_unlink_family: {
        Args: { p_actor: string; p_student: string; p_ip?: string }
        Returns: undefined
      }
    }
    Enums: {
      app_role: "owner" | "manager" | "accountant" | "teacher"
      user_status: "active" | "inactive"
      year_status: "draft" | "open" | "closed"
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {
      app_role: ["owner", "manager", "accountant", "teacher"],
      user_status: ["active", "inactive"],
      year_status: ["draft", "open", "closed"],
    },
  },
} as const
