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
        {:ok, _result} = File.open(path, [:write, :utf8], fun)
        :ok
    end
  end

  defp write_via_tmp(path, stat, fun) do
    {:ok, tmp} = create_tmp(path)

    try do
      {:ok, _result} =
        File.open(tmp, [:write, :utf8], fn io ->
          # 内容をほかのユーザーに読まれないように、書き出す前に権限を合わせる
          # 後でコピーできるように、所有者の読み取り権限は常に付ける
          # 権限を変更できないファイルシステムもあるため、失敗しても続ける
          if stat, do: File.chmod(tmp, permissions(stat) ||| 0o400)
          fun.(io)
        end)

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

  #
  # 空の一時ファイルを、置き換えるファイルと同じディレクトリに作る
  #
  # 作れない場合でも、pathが既にあれば内容のコピーはできるため、システムの一時ディレクトリに作る
  #
  defp create_tmp(path) do
    with {:error, reason} <- create_tmp_in(Path.dirname(path)) do
      case File.lstat(path) do
        {:ok, _stat} -> create_tmp_in(System.tmp_dir!())
        {:error, _reason} -> {:error, reason}
      end
    end
  end

  defp create_tmp_in(dir) do
    # 呼び出し元の乱数の状態を変えないように、独立した状態を使う
    {random, _state} = :rand.uniform_s(1 <<< 64, :rand.seed_s(:exsss))
    tmp = Path.join(dir, ".exyaml-#{Integer.to_string(random, 36)}.tmp")

    with :ok <- File.write(tmp, "", [:exclusive]), do: {:ok, tmp}
  end
end
