defmodule Idavoll.Repo.Migrations.RelaxArtifactSizeCeiling do
  @moduledoc """
  Uploads stay at 5 MB (enforced in validation); the table allows 16 MB so that a redaction
  replacing a short secret with a longer marker cannot violate the constraint.
  """
  use Ecto.Migration

  def up do
    drop constraint(:asset_artifacts, :size_between_1_byte_and_5_mb)

    create constraint(:asset_artifacts, :size_between_1_byte_and_16_mb,
             check: "size_bytes >= 1 AND size_bytes <= 16777216"
           )
  end

  def down do
    drop constraint(:asset_artifacts, :size_between_1_byte_and_16_mb)

    create constraint(:asset_artifacts, :size_between_1_byte_and_5_mb,
             check: "size_bytes >= 1 AND size_bytes <= 5242880"
           )
  end
end
