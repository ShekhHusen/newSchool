import { forwardRef, type InputHTMLAttributes } from "react";
import { Field, controlClass, type FieldProps } from "./field";

export type InputProps = Omit<InputHTMLAttributes<HTMLInputElement>, "id"> & FieldProps;

export const Input = forwardRef<HTMLInputElement, InputProps>(function Input(
  { label, hint, error, required, className, ...rest },
  ref,
) {
  return (
    <Field label={label} hint={hint} error={error} required={required} className={className}>
      {({ id, describedBy, invalid }) => (
        <input
          ref={ref}
          id={id}
          required={required}
          aria-invalid={invalid || undefined}
          aria-describedby={describedBy}
          className={controlClass(invalid)}
          {...rest}
        />
      )}
    </Field>
  );
});
