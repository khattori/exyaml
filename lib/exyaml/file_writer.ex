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

      # まだないファイルは、途中までの内容が残らないように、必ず名前の変更で作る
      {:error, :enoent} ->
        write_via_tmp(follow_links(path), nil, fun)

      # デバイスなどは置き換えられないため、直接書き出す
      # 書き込めないファイルやディレクトリの場合は、ここで開くときにエラーになる
      _ ->
        {:ok, _result} = File.open(path, [:write, :utf8], fun)
        :ok
    end
  end

  defp follow_links(path) do
    case File.read_link(path) do
      {:ok, target} ->
        # ディレクトリもリンクの場合があるため、「..」はここでは解決しない
        if Path.type(target) == :absolute,
          do: follow_links(target),
          else: path |> Path.dirname() |> Path.join(target) |> follow_links()

      {:error, _reason} ->
        path
    end
  end

  defp write_via_tmp(path, stat, fun) do
    {:ok, tmp} = create_tmp(path)
    write_tmp(tmp, stat, fun)

    case replace(tmp, path, stat) do
      {:damaged, reason} ->
        # 元の内容が失われたので、一時ファイルを残して場所を伝える
        raise File.CopyError, reason: reason, source: tmp, destination: path, action: "copy"

      result ->
        File.rm(tmp)
        :ok = result
    end
  end

  defp write_tmp(tmp, stat, fun) do
    {:ok, _result} =
      File.open(tmp, [:write, :utf8], fn io ->
        # 内容をほかのユーザーに読まれないように、書き出す前に権限を合わせる
        # 権限を変更できないファイルシステムもあるため、失敗しても続ける
        if stat, do: File.chmod(tmp, tmp_permissions(tmp, stat))
        fun.(io)
      end)
  catch
    kind, reason ->
      File.rm(tmp)
      :erlang.raise(kind, reason, __STACKTRACE__)
  end

  # 後でコピーできるように、所有者の読み取り権限は常に付ける
  defp tmp_permissions(tmp, stat) do
    case File.stat(tmp) do
      {:ok, %File.Stat{uid: uid, gid: gid}} when uid == stat.uid and gid == stat.gid ->
        permissions(stat) ||| 0o400

      # 所有者やグループが違うと、同じ権限でも読める人が変わるため、所有者だけに限る
      _ ->
        0o600
    end
  end

  #
  # pathの内容を、一時ファイルの内容に置き換える
  #
  # 失敗した場合、元の内容が残っていれば {:error, reason} を、失われていれば {:damaged, reason} を返す
  #
  defp replace(tmp, path, stat) do
    if replaceable?(tmp, path, stat) and File.rename(tmp, path) == :ok,
      do: :ok,
      else: copy(tmp, path, stat)
  end

  defp copy(tmp, path, stat) do
    with {:ok, source} <- :file.open(tmp, [:read, :raw, :binary]) do
      result = copy_from(source, path, stat)
      :file.close(source)
      result
    end
  end

  # 読み取れないファイルは、空にせずに開く方法がないため、領域を先に確保できない
  defp copy_from(source, path, %File.Stat{access: :write}),
    do: copy_from(source, path, [:write], &fill/2)

  defp copy_from(source, path, _stat),
    do: copy_from(source, path, [:read, :write], &overwrite/2)

  defp copy_from(source, path, modes, fun) do
    with {:ok, target} <- :file.open(path, modes ++ [:raw, :binary]) do
      result = fun.(source, target)

      # 書き込みの失敗が、閉じるときに分かるファイルシステムもある
      case {result, :file.close(target)} do
        {:ok, {:error, reason}} -> {:damaged, reason}
        {result, _} -> result
      end
    end
  end

  defp fill(source, target) do
    case :file.copy(source, target) do
      {:ok, _bytes} -> :ok
      {:error, reason} -> {:damaged, reason}
    end
  end

  #
  # 元の内容を消す前に、足りない分を末尾に書き足して、ディスクの領域を確保する
  #
  # 書き足せなければ元の長さに戻す。その後の上書きは、多くのファイルシステムで新しい領域を使わない
  #
  defp overwrite(source, target) do
    with {:ok, new_size} <- :file.position(source, :eof),
         {:ok, old_size} <- :file.position(target, :eof),
         :ok <- extend(source, target, old_size, new_size) do
      with {:ok, 0} <- :file.position(source, 0),
           {:ok, 0} <- :file.position(target, 0),
           {:ok, _bytes} <- :file.copy(source, target, min(old_size, new_size)),
           {:ok, _position} <- :file.position(target, new_size),
           :ok <- :file.truncate(target) do
        :ok
      else
        {:error, reason} -> {:damaged, reason}
      end
    end
  end

  defp extend(source, target, old_size, new_size) when new_size > old_size do
    with {:ok, _position} <- :file.position(source, old_size),
         {:error, reason} <- :file.copy(source, target) do
      with {:ok, _position} <- :file.position(target, old_size),
           :ok <- :file.truncate(target) do
        {:error, reason}
      else
        _ -> {:damaged, reason}
      end
    else
      {:ok, _bytes} -> :ok
      error -> error
    end
  end

  defp extend(_source, _target, _old_size, _new_size), do: :ok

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
