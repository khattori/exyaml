defmodule Exyaml.FileWriter do
  @moduledoc false
  # ファイルへの書き出し
  #
  # 途中で失敗しても元の内容が残るように、一時ファイルに書き出してから置き換える

  import Bitwise

  #
  # pathに書き出すためのデバイスをfunに渡す
  #
  # funが失敗した場合、既存のファイルの内容は変わらず、新しいファイルも作られない
  #
  def write(path, fun) do
    case File.stat(path) do
      {:ok, %File.Stat{type: :regular, access: access} = stat}
      when access in [:write, :read_write] ->
        write_via_tmp(path, stat, fun)

      {:error, :enoent} ->
        write_via_tmp(path, nil, fun)

      # デバイスなどは置き換えられないため、直接書き出す
      # 書き込めないファイルやディレクトリの場合は、ここで開くときにエラーになる
      _ ->
        {:ok, io} = File.open(path, [:write, :utf8])
        write_and_close(io, fun)
    end
  end

  defp write_via_tmp(path, stat, fun) do
    # 同じディレクトリに作れない場合は、システムの一時ディレクトリを使う
    {:ok, tmp, io} =
      with {:error, _reason} <- open_tmp(Path.dirname(path)), do: open_tmp(System.tmp_dir!())

    try do
      # 書き出し中の内容をほかのユーザーに読まれないように、先に権限を合わせる
      # 権限を変更できないファイルシステムもあるため、失敗しても続ける
      if stat, do: File.chmod(tmp, permissions(stat))
      write_and_close(io, fun)

      unless replaceable?(tmp, path, stat) and File.rename(tmp, path) == :ok do
        {:ok, _bytes} = File.copy(tmp, path)
      end

      :ok
    after
      File.rm(tmp)
    end
  end

  #
  # 名前の変更で置き換えてもよいかどうか
  #
  # リンクが切れる場合や、所有者や権限が変わる場合は、内容だけをコピーする
  #
  defp replaceable?(_tmp, path, nil), do: File.lstat(path) == {:error, :enoent}

  defp replaceable?(tmp, path, stat) do
    with {:ok, %File.Stat{type: :regular, links: 1}} <- File.lstat(path),
         {:ok, tmp_stat} <- File.stat(tmp) do
      owner_and_permissions(stat) == owner_and_permissions(tmp_stat)
    else
      _ -> false
    end
  end

  defp owner_and_permissions(stat), do: {stat.uid, stat.gid, permissions(stat)}

  defp permissions(%File.Stat{mode: mode}), do: mode &&& 0o7777

  defp open_tmp(dir) do
    tmp = Path.join(dir, ".exyaml-#{Integer.to_string(:rand.uniform(1 <<< 64), 36)}.tmp")

    with {:ok, io} <- File.open(tmp, [:write, :exclusive, :utf8]), do: {:ok, tmp, io}
  end

  defp write_and_close(io, fun) do
    fun.(io)
    :ok = File.close(io)
  after
    # 失敗した場合も閉じる（すでに閉じている場合は何も起きない）
    File.close(io)
  end
end
