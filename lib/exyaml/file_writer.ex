defmodule Exyaml.FileWriter do
  @moduledoc false
  # ファイルへの書き出し
  #
  # 途中で失敗しても元の内容が残るように、一時ファイルに書き出してから置き換える

  import Bitwise

  # 標準出力と標準エラー出力を指すパスと、それを開いているプロセス
  @standard_devices %{
    "/dev/stdout" => :user,
    "/dev/fd/1" => :user,
    "/proc/self/fd/1" => :user,
    "/dev/stderr" => :standard_error,
    "/dev/fd/2" => :standard_error,
    "/proc/self/fd/2" => :standard_error
  }

  # 標準出力などに一度に書く文字数
  @chunk_size 65_536

  #
  # pathに書き出すためのデバイスをfunに渡す
  #
  # funが失敗した場合、既存のファイルの内容は変わらず、新しいファイルも作られない
  #
  # 空のパスは、データを処理する前にエラーにする
  def write("", _fun), do: raise(File.Error, reason: :enoent, action: "open", path: "")

  def write(path, fun) do
    case File.stat(path) do
      {:ok, %File.Stat{type: :regular} = stat} ->
        case standard_device(Path.absname(path)) do
          nil -> write_to_file(path, stat, fun)
          # 既に開いているため、パスでは書き込めないファイルでも書ける
          device -> write_to_standard_device(device, path, stat, fun)
        end

      # まだないファイルは、途中までの内容が残らないように、必ず名前の変更で作る
      {:error, :enoent} ->
        write_via_tmp(follow_links(path), path, nil, fun)

      # デバイスなどは置き換えられないため、直接書き出す
      _ ->
        write_directly(path, fun)
    end
  end

  defp write_to_file(path, %File.Stat{access: access} = stat, fun)
       when access in [:write, :read_write],
       do: write_via_tmp(path, path, stat, fun)

  defp write_to_file(path, _stat, fun), do: write_directly(path, fun)

  # 書き込めないファイルやディレクトリの場合は、開くときにエラーになる
  defp write_directly(path, fun) do
    File.open!(path, [:write, :utf8], fun)
    :ok
  end

  defp follow_links(path) do
    case next_link(path) do
      nil -> path
      target -> follow_links(target)
    end
  end

  # リンクを1つだけたどる。リンクでなければnilを返す
  defp next_link(path) do
    # File.read_link/1は、リンク先の名前がUTF-8でないとエラーになる
    case :file.read_link_all(path) do
      {:ok, target} ->
        target = IO.chardata_to_string(target)

        # ディレクトリもリンクの場合があるため、「..」はここでは解決しない
        if Path.type(target) == :absolute,
          do: target,
          else: path |> Path.dirname() |> Path.join(target)

      {:error, _reason} ->
        nil
    end
  end

  # pathが標準出力などを指していれば、それを開いているプロセスを返す
  defp standard_device(nil), do: nil

  defp standard_device(path),
    do: @standard_devices[path] || path |> next_link() |> standard_device()

  #
  # ファイルにリダイレクトされた標準出力などの続きに書き出す
  #
  # パスで開き直すと書き込む位置が先頭に戻り、それまでの出力を上書きするため、
  # 既に開いているプロセスを通して書く
  #
  defp write_to_standard_device(device, path, stat, fun) do
    tmp =
      case create_tmp_in_system_dir(:enoent) do
        {:ok, tmp} -> tmp
        {:error, action, reason} -> raise File.Error, reason: reason, action: action, path: path
      end

    write_tmp(tmp, path, stat, fun)

    # プロセスが止まっていればオプションを取れないが、その場合は書き込むときにエラーになる
    opts = with {:error, _reason} <- :io.getopts(device), do: []

    # 対話中の標準エラー出力は、改行をCRLFに変える。ファイルには不要なので、書く間だけ止める
    if opts[:onlcr], do: :io.setopts(device, onlcr: false)

    try do
      # ロケールがUTF-8でない場合も、ファイルと同じUTF-8で書く
      raw? = opts[:encoding] == :latin1
      File.open!(tmp, [:read, :utf8], &copy_to_device(&1, device, raw?))
    after
      if opts[:onlcr], do: :io.setopts(device, onlcr: true)
      File.rm(tmp)
    end
  end

  defp copy_to_device(source, device, raw?) do
    case IO.read(source, @chunk_size) do
      :eof ->
        :ok

      text when is_binary(text) ->
        write_to_device(device, text, raw?)
        copy_to_device(source, device, raw?)
    end
  end

  defp write_to_device(device, text, false), do: IO.write(device, text)

  defp write_to_device(device, text, true) do
    # IO.binwrite/2は、失敗してもエラーにならない版がある
    with {:error, reason} <- :file.write(device, text),
         do: raise(ErlangError, original: reason)
  end

  # given_pathは、呼び出し元が渡したパス。リンクをたどる前のもので、エラーで示すために使う
  defp write_via_tmp(path, given_path, stat, fun) do
    tmp =
      case create_tmp(path) do
        {:ok, tmp} ->
          tmp

        {:error, action, reason} ->
          raise File.Error, reason: reason, action: action, path: given_path
      end

    write_tmp(tmp, given_path, stat, fun)

    case replace(tmp, path, stat) do
      {:damaged, reason} ->
        # 元の内容が失われたので、一時ファイルを残して場所を伝える
        raise File.CopyError, reason: reason, source: tmp, destination: path, action: "copy"

      {:error, reason} ->
        File.rm(tmp)
        raise File.Error, reason: reason, action: "write to", path: given_path

      :ok ->
        File.rm(tmp)
        :ok
    end
  end

  defp write_tmp(tmp, given_path, stat, fun) do
    result =
      File.open(tmp, [:write, :utf8], fn io ->
        # 内容をほかのユーザーに読まれないように、元の権限に合わせるのは置き換える直前にする
        # 権限を変更できないファイルシステムもあるため、失敗しても続ける
        if stat, do: File.chmod(tmp, 0o600)
        fun.(io)
      end)

    with {:error, reason} <- result,
         do:
           raise(File.Error,
             reason: reason,
             action: create_tmp_action(Path.dirname(tmp)),
             path: given_path
           )
  catch
    kind, reason ->
      File.rm(tmp)
      :erlang.raise(kind, reason, __STACKTRACE__)
  end

  #
  # pathの内容を、一時ファイルの内容に置き換える
  #
  # 失敗した場合、元の内容が残っていれば {:error, reason} を、失われていれば {:damaged, reason} を返す
  #
  defp replace(tmp, path, stat) do
    cond do
      # 書き出している間に削除された場合は、元の権限で作り直す
      stat != nil and File.stat(path) == {:error, :enoent} ->
        if same_owner?(tmp, stat), do: File.chmod(tmp, permissions(stat))
        File.rename(tmp, follow_links(path))

      replaceable?(tmp, path, stat) and File.rename(tmp, path) == :ok ->
        :ok

      true ->
        # 失敗して一時ファイルを残す場合のために、所有者だけが読めるように戻す
        if stat, do: File.chmod(tmp, 0o600)
        copy(tmp, path, stat)
    end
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

  defp replaceable?(tmp, path, _stat) do
    # 書き出している間に権限などが変わることもあるため、今の状態に合わせる
    with true <- Path.dirname(tmp) == Path.dirname(path),
         {:ok, %File.Stat{type: :regular, links: 1, access: access} = stat}
         when access in [:write, :read_write] <- File.lstat(path),
         true <- same_owner?(tmp, stat) do
      File.chmod(tmp, permissions(stat))
      match?({:ok, tmp_stat} when tmp_stat.mode == stat.mode, File.stat(tmp))
    else
      _ -> false
    end
  end

  # 所有者やグループが違うと、同じ権限でも読める人が変わる
  defp same_owner?(tmp, stat) do
    match?(
      {:ok, tmp_stat} when tmp_stat.uid == stat.uid and tmp_stat.gid == stat.gid,
      File.stat(tmp)
    )
  end

  defp permissions(%File.Stat{mode: mode}), do: mode &&& 0o7777

  #
  # 空の一時ファイルを、置き換えるファイルと同じディレクトリに作る
  #
  # 作れない場合でも、pathが既にあれば内容のコピーはできるため、システムの一時ディレクトリに作る
  # 失敗した場合は、エラーで示す操作と理由を返す
  #
  defp create_tmp(path) do
    with {:error, reason} <- create_tmp_in(Path.dirname(path)) do
      case File.lstat(path) do
        {:ok, _stat} -> create_tmp_in_system_dir(reason)
        {:error, _reason} -> {:error, "open", reason}
      end
    end
  end

  defp create_tmp_in_system_dir(reason) do
    case System.tmp_dir() do
      nil ->
        action = "create a temporary file (set TMPDIR to a writable directory) for"
        {:error, action, reason}

      dir ->
        with {:error, reason} <- create_tmp_in(dir),
             do: {:error, create_tmp_action(dir), reason}
    end
  end

  # 一時ファイルを用意できないときに、File.Errorで示す操作
  defp create_tmp_action(dir), do: "create a temporary file in #{inspect(dir)} for"

  defp create_tmp_in(dir) do
    # 呼び出し元の乱数の状態を変えないように、独立した状態を使う
    {random, _state} = :rand.uniform_s(1 <<< 64, :rand.seed_s(:exsss))
    tmp = Path.join(dir, ".exyaml-#{Integer.to_string(random, 36)}.tmp")

    with :ok <- File.write(tmp, "", [:exclusive]), do: {:ok, tmp}
  end
end
