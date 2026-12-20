# Atualizador do bot. Fica em <pasta do bot>\atualizador\ e so mexe dentro da pasta do bot.
# Nunca toca em storage\ nem vBot_configs\, e nunca devolve arquivo que a pessoa apagou.
# Modo Reparar instalacao: confere TODOS os arquivos do pacote (nao so os da versao nova) e restaura o que
# estiver diferente ou faltando, inclusive rotas e targets. Arquivos que nao estao no pacote nao sao tocados.
param(
  [switch]$Automatico,        # chamada na abertura: fica quieto se nao houver o que perguntar
  [string]$PastaBot,
  [string]$Origem,            # pasta local ou endereco https com manifest.json e arquivos\
  [switch]$Reparar,           # abre direto o reparo da instalacao
  [string]$Resposta,          # testes: agora | depois | nunca | desfazer | reparar | verificar | recusados (sem janela)
  [string]$Marcar = '',       # testes: itens opcionais a marcar, separados por ;
  [string]$Desmarcar = '',    # testes: itens a desmarcar, separados por ;
  [string]$Captura,           # testes: salva a imagem da janela e sai
  [switch]$SemAutoAtualizar,  # usado na reabertura, depois que o atualizador se atualiza
  [switch]$Recusados          # abre direto a lista de arquivos recusados
)
$ErrorActionPreference = 'Stop'
if (-not $PastaBot) { $PastaBot = Split-Path -Parent $PSScriptRoot }
$PastaBot = [IO.Path]::GetFullPath($PastaBot).TrimEnd('\')
$Dados = Join-Path $PastaBot 'atualizador'
$ArqEstado = Join-Path $Dados 'estado.json'
$ArqConfig = Join-Path $Dados 'config.json'
$Texto = @('.lua', '.otui', '.ui', '.cfg', '.json', '.txt', '.ps1')
$Latin = [Text.Encoding]::GetEncoding(28591)
$Utf8 = New-Object Text.UTF8Encoding($false)

function Read-Json($path) {
  if (-not [IO.File]::Exists($path)) { return $null }
  return [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) | ConvertFrom-Json
}

function Save-Estado {
  [IO.Directory]::CreateDirectory($Dados) | Out-Null
  [IO.File]::WriteAllText($ArqEstado, (ConvertTo-Json $script:Estado -Depth 5), $Utf8)
}

function Show-Aviso($texto) {
  if ($Resposta -or $Captura) { Write-Output $texto; return }
  Add-Type -AssemblyName System.Windows.Forms
  [Windows.Forms.MessageBox]::Show($texto, 'Atualizador do bot') | Out-Null
}

function Get-Numero($versao) { return [version]$versao }

function Get-Digest([byte[]]$bytes, $caminho) {
  if ($Texto -contains [IO.Path]::GetExtension($caminho).ToLower()) {
    $bytes = $Latin.GetBytes($Latin.GetString($bytes).Replace("`r`n", "`n"))
  }
  $sha = [Security.Cryptography.SHA256]::Create()
  return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLower()
}

# caminho do manifesto -> caminho real; recusa tudo que saia da pasta ou toque em dados pessoais
function Get-Destino($caminho) {
  if (-not $caminho -or $caminho.Contains(':') -or $caminho.StartsWith('/') -or $caminho.StartsWith('\')) {
    throw "caminho invalido no manifesto: $caminho"
  }
  $full = [IO.Path]::GetFullPath((Join-Path $PastaBot $caminho.Replace('/', '\')))
  if (-not $full.StartsWith($PastaBot + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw "caminho fora da pasta do bot: $caminho"
  }
  $primeiro = $full.Substring($PastaBot.Length + 1).Split('\')[0].ToLower()
  if (@('storage', 'vbot_configs', 'atualizador', 'verificar atualizacoes.bat') -contains $primeiro) {
    throw "o manifesto tentou alterar dados protegidos: $caminho"
  }
  return $full
}

function Get-Remoto($relativo) {
  if ($Origem -match '^https://') {
    $url = $Origem.TrimEnd('/') + '/' + (($relativo.Split('/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/')
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $pedido = [Net.HttpWebRequest]::Create($url)
    $pedido.Timeout = 8000
    $pedido.UserAgent = 'atualizador-bot'
    $resp = $pedido.GetResponse()
    try {
      $memoria = New-Object IO.MemoryStream
      $resp.GetResponseStream().CopyTo($memoria)
      return , $memoria.ToArray()
    } finally { $resp.Close() }
  }
  if ($Origem -match '^\w+://') { throw 'a origem precisa ser https ou uma pasta local' }
  return , [IO.File]::ReadAllBytes((Join-Path $Origem $relativo.Replace('/', '\')))
}

# troca este proprio script quando o publicado for diferente; qualquer falha mantem o atual
function Update-Atualizador($manifesto) {
  $novo = $manifesto.atualizador
  $eu = [IO.Path]::GetFullPath((Join-Path $Dados 'atualizador.ps1'))
  if (-not $novo -or $PSCommandPath -ne $eu) { return $false }
  if ((Get-Digest ([IO.File]::ReadAllBytes($eu)) $eu) -eq $novo.hash) { return $false }
  try {
    $bytes = Get-Remoto 'atualizador/atualizador.ps1'
    if ((Get-Digest $bytes $eu) -ne $novo.hash) { return $false }
    $erros = $null
    $codigo = [Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF)
    [void][Management.Automation.Language.Parser]::ParseInput($codigo, [ref]$null, [ref]$erros)
    if ($erros.Count) { return $false }
    [IO.File]::Copy($eu, "$eu.anterior", $true)
    [IO.File]::WriteAllBytes($eu, $bytes)
    return $true
  } catch { return $false }
}

# o arquivo $caminho substitui um que a pessoa tinha em outro lugar (manifesto.renomeados)?
function Test-Herdado($manifesto, $caminho) {
  foreach ($r in @($manifesto.renomeados)) {
    if ($r.para -eq $caminho -and [IO.File]::Exists((Get-Destino $r.de))) { return $true }
  }
  return $false
}

# .lua antigos da raiz que o cliente carregaria junto com o loader novo: saem mesmo se foram alterados (o backup guarda)
function Get-Legados($manifesto, $itens) {
  $extra = @()
  foreach ($caminho in @($manifesto.legados)) {
    if (-not $caminho) { continue }
    if (@($itens | Where-Object { $_.caminho -eq $caminho }).Count) { continue }
    if ([IO.File]::Exists((Get-Destino $caminho))) {
      $extra += [pscustomobject]@{ acao = 'remover'; caminho = $caminho; hash = ''; opcional = $false; marcado = $true; texto = '' }
    }
  }
  return $extra
}

# o que muda para ESTA pasta
function Get-Plano($manifesto) {
  $itens = @()
  foreach ($a in $manifesto.arquivos) {
    $destino = Get-Destino $a.caminho
    if ([IO.File]::Exists($destino)) {
      $local = Get-Digest ([IO.File]::ReadAllBytes($destino)) $a.caminho
      if ($local -eq $a.hash) { continue }
      if (@($a.anteriores) -contains $local) {
        $itens += [pscustomobject]@{ acao = 'atualizar'; caminho = $a.caminho; hash = $a.hash; opcional = $false; marcado = $true; texto = '' }
      } else {
        $itens += [pscustomobject]@{ acao = 'substituir'; caminho = $a.caminho; hash = $a.hash; opcional = $true; marcado = $false
          texto = "$($a.caminho): este arquivo foi alterado no seu bot. Substituir?" }
      }
    } else {
      if ((Get-Numero $a.desde) -le (Get-Numero $script:Estado.versao)) { continue }   # a pessoa apagou
      if (@($script:Estado.recusados) -contains $a.caminho) { continue }
      # arquivo que so mudou de lugar: quem ja tinha o antigo (raiz) recebe o novo sem perguntar
      $herdado = Test-Herdado $manifesto $a.caminho
      $pergunta = ($a.tipo -ne 'essencial') -and -not $herdado
      $descricao = if ($a.descricao) { $a.descricao } else { 'arquivo novo' }
      $itens += [pscustomobject]@{ acao = 'instalar'; caminho = $a.caminho; hash = $a.hash; opcional = $pergunta
        marcado = (($a.tipo -ne 'personagem') -or $herdado); texto = "Novo - $($a.caminho): $descricao" }
    }
  }
  foreach ($r in $manifesto.removidos) {
    $destino = Get-Destino $r.caminho
    if ([IO.File]::Exists($destino) -and @($r.anteriores) -contains (Get-Digest ([IO.File]::ReadAllBytes($destino)) $r.caminho)) {
      $itens += [pscustomobject]@{ acao = 'remover'; caminho = $r.caminho; hash = ''; opcional = $false; marcado = $true; texto = '' }
    }
  }
  $itens += Get-Legados $manifesto $itens
  return $itens
}

# reparo: compara TODOS os arquivos do pacote com a pasta (codigo, rotas, targets)
function Get-PlanoReparo($manifesto) {
  $itens = @()
  foreach ($a in $manifesto.arquivos) {
    $destino = Get-Destino $a.caminho
    $dado = $a.caminho -match '^(cavebot_configs|targetbot_configs)/'
    if ([IO.File]::Exists($destino)) {
      $local = Get-Digest ([IO.File]::ReadAllBytes($destino)) $a.caminho
      if ($local -eq $a.hash) { continue }
      $itens += [pscustomobject]@{ acao = 'reparar'; caminho = $a.caminho; hash = $a.hash; opcional = $dado; marcado = $true
        texto = "$($a.caminho): diferente do pacote" }
    } else {
      if ($a.tipo -eq 'personagem') { continue }
      if (@($script:Estado.recusados) -contains $a.caminho) { continue }
      $itens += [pscustomobject]@{ acao = 'instalar'; caminho = $a.caminho; hash = $a.hash
        opcional = ($dado -or $a.tipo -eq 'opcional'); marcado = $true; texto = "$($a.caminho): faltando" }
    }
  }
  foreach ($r in $manifesto.removidos) {
    $destino = Get-Destino $r.caminho
    if ([IO.File]::Exists($destino) -and @($r.anteriores) -contains (Get-Digest ([IO.File]::ReadAllBytes($destino)) $r.caminho)) {
      $itens += [pscustomobject]@{ acao = 'remover'; caminho = $r.caminho; hash = ''; opcional = $false; marcado = $true; texto = '' }
    }
  }
  $itens += Get-Legados $manifesto $itens
  return $itens
}

# janela de progresso: mostra o arquivo da vez (nao aparece nos testes sem janela)
function Open-Progresso($total) {
  if ($Resposta -or $Captura -or $total -lt 1) { return $null }
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  [Windows.Forms.Application]::EnableVisualStyles()
  $f = New-Object Windows.Forms.Form
  $f.Text = 'Atualizador do bot'
  $f.ClientSize = New-Object Drawing.Size(520, 104)
  $f.FormBorderStyle = 'FixedDialog'; $f.ControlBox = $false; $f.StartPosition = 'CenterScreen'; $f.TopMost = $true
  $f.Font = New-Object Drawing.Font('Segoe UI', 9)
  $acao = New-Object Windows.Forms.Label
  $acao.SetBounds(14, 12, 492, 18)
  $arquivo = New-Object Windows.Forms.Label
  $arquivo.SetBounds(14, 32, 492, 18)
  $arquivo.AutoEllipsis = $true
  $barra = New-Object Windows.Forms.ProgressBar
  $barra.SetBounds(14, 58, 492, 22)
  $barra.Maximum = $total
  $aviso = New-Object Windows.Forms.Label
  $aviso.SetBounds(14, 84, 492, 18)
  $aviso.Text = 'Aguarde terminar antes de recarregar o bot.'
  $f.Controls.AddRange(@($acao, $arquivo, $barra, $aviso))
  $f.Show()
  [Windows.Forms.Application]::DoEvents()
  return @{ form = $f; acao = $acao; arquivo = $arquivo; barra = $barra; total = $total; feito = 0 }
}

# $texto = o que esta sendo feito agora; a barra marca os passos ja concluidos
function Step-Progresso($p, $texto, $caminho) {
  if (-not $p) { return }
  $p.barra.Value = [Math]::Min($p.feito, $p.total)
  $p.feito++
  $p.acao.Text = "$texto ($($p.feito) de $($p.total))"
  $p.arquivo.Text = $caminho
  [Windows.Forms.Application]::DoEvents()
}

function Close-Progresso($p) {
  if (-not $p) { return }
  $p.barra.Value = $p.total
  [Windows.Forms.Application]::DoEvents()
  $p.form.Close()
  $p.form.Dispose()
}

# $SoExtras: instalando recusados; nao muda a versao e so tira da lista o que foi instalado
function Install-Plano($manifesto, $itens, [switch]$SoExtras) {
  $escolhidos = @($itens | Where-Object { $_.marcado })
  # baixa e confere tudo antes de mexer em qualquer arquivo
  $baixados = @{}
  $nomes = @{ atualizar = 'Atualizando'; substituir = 'Substituindo'; instalar = 'Instalando'; remover = 'Removendo'; reparar = 'Restaurando' }
  $progresso = Open-Progresso ($escolhidos.Count + @($escolhidos | Where-Object { $_.acao -ne 'remover' }).Count)
  try {
  foreach ($i in $escolhidos) {
    if ($i.acao -eq 'remover') { continue }
    Step-Progresso $progresso 'Baixando' $i.caminho
    $bytes = Get-Remoto ('arquivos/' + $i.caminho)
    if ((Get-Digest $bytes $i.caminho) -ne $i.hash) { throw "download incompleto ou diferente: $($i.caminho)" }
    $baixados[$i.caminho] = $bytes
  }
  $copia = Join-Path $Dados ('backup\' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
  [IO.Directory]::CreateDirectory($copia) | Out-Null
  $criados = @(); $guardados = @()
  try {
    foreach ($i in $escolhidos) {
      Step-Progresso $progresso $nomes[$i.acao] $i.caminho
      $destino = Get-Destino $i.caminho
      if ([IO.File]::Exists($destino)) {
        $reserva = Join-Path $copia $i.caminho.Replace('/', '\')
        [IO.Directory]::CreateDirectory((Split-Path -Parent $reserva)) | Out-Null
        [IO.File]::Copy($destino, $reserva, $true)
        $guardados += $i.caminho
      } else { $criados += $i.caminho }
      if ($i.acao -eq 'remover') { [IO.File]::Delete($destino); continue }
      [IO.Directory]::CreateDirectory((Split-Path -Parent $destino)) | Out-Null
      [IO.File]::WriteAllBytes($destino, $baixados[$i.caminho])
    }
  } catch {
    Restore-Copia $copia $guardados $criados
    throw
  }
  } finally { Close-Progresso $progresso }
  $recusados = if ($SoExtras) {
    $instalados = @($escolhidos | ForEach-Object { $_.caminho })
    @($script:Estado.recusados | Where-Object { $instalados -notcontains $_ })
  } else {
    @($script:Estado.recusados) + @($itens | Where-Object { -not $_.marcado -and $_.acao -eq 'instalar' } | ForEach-Object { $_.caminho })
  }
  $script:Estado.desfazer = [pscustomobject]@{ copia = $copia; guardados = @($guardados); criados = @($criados)
    versao = $script:Estado.versao; recusados = @($script:Estado.recusados) }
  $script:Estado.recusados = @($recusados | Select-Object -Unique)
  if (-not $SoExtras) {
    $script:Estado.versao = $manifesto.versao
    $script:Estado.lembrarApos = ''
  }
  Save-Estado
  return $escolhidos.Count
}

function Restore-Copia($copia, $guardados, $criados) {
  foreach ($c in @($criados)) {
    $destino = Get-Destino $c
    if ([IO.File]::Exists($destino)) { [IO.File]::Delete($destino) }
  }
  foreach ($c in @($guardados)) {
    [IO.File]::Copy((Join-Path $copia $c.Replace('/', '\')), (Get-Destino $c), $true)
  }
}

function Undo-Ultima {
  $d = $script:Estado.desfazer
  if (-not $d) { Show-Aviso 'Não há atualização para desfazer.'; return }
  Restore-Copia $d.copia $d.guardados $d.criados
  $script:Estado.versao = $d.versao
  $script:Estado.recusados = @($d.recusados)
  $script:Estado.desfazer = $null
  Save-Estado
  Show-Aviso "Desfeito. Versão atual: $($d.versao). Recarregue o bot no jogo."
}

function New-Janela($manifesto, $itens, [switch]$Reparo) {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  [Windows.Forms.Application]::EnableVisualStyles()
  $f = New-Object Windows.Forms.Form
  $f.Text = 'Atualização do bot'
  $f.ClientSize = New-Object Drawing.Size(520, 430)
  $f.FormBorderStyle = 'FixedDialog'
  $f.MaximizeBox = $false
  $f.StartPosition = 'CenterScreen'
  $f.TopMost = $true
  $f.Font = New-Object Drawing.Font('Segoe UI', 9)

  $titulo = New-Object Windows.Forms.Label
  $titulo.Text = if ($Reparo) { "Reparar instalação (pacote $($manifesto.versao), o seu é o $($script:Estado.versao))`r`nBot: $(Split-Path -Leaf $PastaBot)" } else {
    "Versão $($manifesto.versao) disponível (a sua é a $($script:Estado.versao))`r`nBot: $(Split-Path -Leaf $PastaBot)" }
  $titulo.SetBounds(14, 10, 492, 36)
  $f.Controls.Add($titulo)

  $linhas = if ($Reparo) {
    @("- Confere cada arquivo do bot com o pacote e restaura o que estiver diferente ou faltando.",
      "- Não mexe em storage, configurações, nem em arquivos que não são do pacote.",
      "- Faz backup antes; dá para desfazer abrindo o atualizador de novo.")
  } else { @($manifesto.notas | ForEach-Object { "- $_" }) }
  $fixos = @($itens | Where-Object { -not $_.opcional })
  if ($fixos.Count) {
    $linhas += ''
    $linhas += 'Arquivos que serão alterados:'
    $nomes = @{ atualizar = 'atualizar'; instalar = 'novo'; remover = 'remover'; reparar = 'restaurar' }
    $linhas += $fixos | ForEach-Object { "  $($nomes[$_.acao]): $($_.caminho)" }
  }
  $notas = New-Object Windows.Forms.TextBox
  $notas.Multiline = $true; $notas.ReadOnly = $true; $notas.ScrollBars = 'Vertical'
  $notas.Text = $linhas -join "`r`n"
  $notas.SetBounds(14, 52, 492, 180)
  $notas.TabStop = $false
  $f.Controls.Add($notas)

  $opcionais = @($itens | Where-Object { $_.opcional })
  $rotulo = New-Object Windows.Forms.Label
  $rotulo.Text = if ($Reparo -and $opcionais.Count) { 'Rotas, targets e opcionais (marcados serão restaurados):' }
    elseif ($opcionais.Count) { 'Marque o que você também quer:' } else { 'Seus arquivos apagados e configurações não serão alterados.' }
  $rotulo.SetBounds(14, 240, 492, 18)
  $f.Controls.Add($rotulo)

  $lista = New-Object Windows.Forms.CheckedListBox
  $lista.CheckOnClick = $true
  $lista.HorizontalScrollbar = $true
  $lista.SetBounds(14, 262, 492, 110)
  foreach ($o in $opcionais) { [void]$lista.Items.Add($o.texto, $o.marcado) }
  $lista.Visible = [bool]$opcionais.Count
  $f.Controls.Add($lista)

  # aberta pela pessoa: so atualizar ou nao. Os adiamentos so fazem sentido na chamada automatica.
  $botoes = if ($Reparo) {
    @(@('Reparar agora', 'Yes', 150), @('Fechar', 'Cancel', 150))
  } elseif ($Automatico) {
    @(@('Atualizar agora', 'Yes', 150), @('Lembrar mais tarde', 'Retry', 150), @('Não perguntar novamente', 'Ignore', 172))
  } else {
    @(@('Atualizar agora', 'Yes', 150), @('Agora não', 'Cancel', 150), @('Reparar instalação', 'Abort', 150))
  }
  $x = 14
  foreach ($b in $botoes) {
    $botao = New-Object Windows.Forms.Button
    $botao.Text = $b[0]; $botao.DialogResult = $b[1]
    $botao.SetBounds($x, 386, $b[2], 32)
    $f.Controls.Add($botao)
    $x += $b[2] + 10
  }
  return @{ form = $f; lista = $lista; opcionais = $opcionais }
}

# o que a pessoa recusou, ainda esta no pacote e nao existe na pasta
function Get-PlanoRecusados($manifesto) {
  $itens = @()
  foreach ($a in $manifesto.arquivos) {
    if (@($script:Estado.recusados) -notcontains $a.caminho) { continue }
    if ([IO.File]::Exists((Get-Destino $a.caminho))) { continue }
    $descricao = if ($a.descricao) { $a.descricao } else { 'arquivo opcional' }
    $itens += [pscustomobject]@{ acao = 'instalar'; caminho = $a.caminho; hash = $a.hash; opcional = $true; marcado = $false
      texto = "$($a.caminho): $descricao" }
  }
  return $itens
}

function New-JanelaRecusados($itens) {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  [Windows.Forms.Application]::EnableVisualStyles()
  $f = New-Object Windows.Forms.Form
  $f.Text = 'Arquivos recusados'
  $f.ClientSize = New-Object Drawing.Size(520, 330)
  $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.StartPosition = 'CenterScreen'; $f.TopMost = $true
  $f.Font = New-Object Drawing.Font('Segoe UI', 9)
  $rotulo = New-Object Windows.Forms.Label
  $rotulo.Text = "Itens que você não quis em atualizações anteriores. Marque o que quer baixar agora.`r`nBot: $(Split-Path -Leaf $PastaBot)"
  $rotulo.SetBounds(14, 10, 492, 36)
  $lista = New-Object Windows.Forms.CheckedListBox
  $lista.CheckOnClick = $true; $lista.HorizontalScrollbar = $true
  $lista.SetBounds(14, 52, 492, 220)
  foreach ($i in $itens) { [void]$lista.Items.Add($i.texto, $false) }
  $baixar = New-Object Windows.Forms.Button
  $baixar.Text = 'Baixar marcados'; $baixar.DialogResult = 'Yes'
  $baixar.SetBounds(14, 286, 150, 32)
  $fechar = New-Object Windows.Forms.Button
  $fechar.Text = 'Fechar'; $fechar.DialogResult = 'Cancel'
  $fechar.SetBounds(174, 286, 150, 32)
  $f.Controls.AddRange(@($rotulo, $lista, $baixar, $fechar))
  return @{ form = $f; lista = $lista }
}

function Invoke-Recusados($manifesto) {
  $itens = @(Get-PlanoRecusados $manifesto)
  if (-not $itens.Count) { Show-Aviso 'Você não tem arquivos recusados para baixar.'; return }
  if ($Resposta) {
    $sim = $Marcar.Split(';')
    foreach ($i in $itens) { if ($sim -contains $i.caminho) { $i.marcado = $true } }
    $itens | ForEach-Object { Write-Output ("recusado: {0} | marcado={1}" -f $_.caminho, $_.marcado) }
  } else {
    $janela = New-JanelaRecusados $itens
    if ($Captura) {
      $janela.form.Show()
      [Windows.Forms.Application]::DoEvents()
      $imagem = New-Object Drawing.Bitmap($janela.form.Width, $janela.form.Height)
      $janela.form.DrawToBitmap($imagem, (New-Object Drawing.Rectangle(0, 0, $imagem.Width, $imagem.Height)))
      $imagem.Save($Captura)
      $janela.form.Close()
      return
    }
    if ("$($janela.form.ShowDialog())" -ne 'Yes') { return }
    for ($n = 0; $n -lt $itens.Count; $n++) { $itens[$n].marcado = $janela.lista.GetItemChecked($n) }
  }
  if (-not @($itens | Where-Object { $_.marcado }).Count) { Show-Aviso 'Nenhum arquivo marcado.'; return }
  $total = Install-Plano $manifesto $itens -SoExtras
  Show-Aviso "$total arquivo(s) baixado(s). Recarregue o bot no jogo.`r`nPara desfazer, abra o atualizador de novo."
}

# pequena janela com botoes: devolve o valor do botao clicado (ou $null)
function Show-Menu($texto, $botoes) {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $f = New-Object Windows.Forms.Form
  $f.Text = 'Atualizador do bot'
  $f.ClientSize = New-Object Drawing.Size([Math]::Max(500, 18 + 200 * @($botoes).Count), 130)
  $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.StartPosition = 'CenterScreen'; $f.TopMost = $true
  $f.Font = New-Object Drawing.Font('Segoe UI', 9)
  $rotulo = New-Object Windows.Forms.Label
  $rotulo.Text = $texto
  $rotulo.SetBounds(14, 12, 472, 50)
  $f.Controls.Add($rotulo)
  $script:escolhaMenu = $null
  $x = 14
  foreach ($b in $botoes) {
    $botao = New-Object Windows.Forms.Button
    $botao.Text = $b[0]; $botao.Tag = $b[1]
    $botao.SetBounds($x, 80, 190, 32)
    $botao.Add_Click({ param($quem, $e) $script:escolhaMenu = $quem.Tag; $quem.FindForm().Close() })
    $f.Controls.Add($botao)
    $x += 200
  }
  [void]$f.ShowDialog()
  return $script:escolhaMenu
}

function Invoke-Reparo($manifesto) {
  $itens = @(Get-PlanoReparo $manifesto)
  if (-not $itens.Count) {
    Show-Aviso "Tudo certo: todos os arquivos do bot conferem com o pacote $($manifesto.versao).`r`nSuas configurações e arquivos pessoais não foram tocados."
    return
  }
  if ($Resposta) {
    $sim = $Marcar.Split(';'); $nao = $Desmarcar.Split(';')
    foreach ($i in $itens) {
      if ($sim -contains $i.caminho) { $i.marcado = $true }
      if ($nao -contains $i.caminho) { $i.marcado = $false }
    }
    $itens | ForEach-Object { Write-Output ("plano: {0} | {1} | opcional={2} marcado={3}" -f $_.acao, $_.caminho, $_.opcional, $_.marcado) }
    if ($Resposta -eq 'verificar') { return }
  } else {
    $janela = New-Janela $manifesto $itens -Reparo
    if ($Captura) {
      $janela.form.Show()
      [Windows.Forms.Application]::DoEvents()
      $imagem = New-Object Drawing.Bitmap($janela.form.Width, $janela.form.Height)
      $janela.form.DrawToBitmap($imagem, (New-Object Drawing.Rectangle(0, 0, $imagem.Width, $imagem.Height)))
      $imagem.Save($Captura)
      $janela.form.Close()
      return
    }
    if ("$($janela.form.ShowDialog())" -ne 'Yes') { return }
    for ($n = 0; $n -lt $janela.opcionais.Count; $n++) { $janela.opcionais[$n].marcado = $janela.lista.GetItemChecked($n) }
  }
  $total = Install-Plano $manifesto $itens
  Show-Aviso "Reparo concluído: $total arquivos restaurados (pacote $($manifesto.versao)). Recarregue o bot no jogo.`r`nPara desfazer, abra o atualizador de novo."
}

# ------------------------------------------------------------------
try {
  $config = Read-Json $ArqConfig
  if (-not $Origem -and $config) { $Origem = $config.origem }
  $lido = Read-Json $ArqEstado
  # sem estado: pasta montada antes de existir o atualizador (versao 0.9.0)
  $script:Estado = [pscustomobject]@{ versao = '0.9.0'; recusados = @(); naoPerguntar = $false; lembrarApos = ''; desfazer = $null }
  if ($lido) {
    foreach ($p in $lido.PSObject.Properties) { $script:Estado.($p.Name) = $p.Value }
  }

  if ($Resposta -eq 'desfazer') { Undo-Ultima; exit 0 }
  if ($Automatico) {
    if ($script:Estado.naoPerguntar) { exit 0 }
    if ($script:Estado.lembrarApos -and [datetime]$script:Estado.lembrarApos -gt (Get-Date)) { exit 0 }
  }
  if (-not $Origem) { throw 'origem das atualizacoes nao configurada (atualizador\config.json)' }

  $manifesto = [Text.Encoding]::UTF8.GetString((Get-Remoto 'manifest.json')).TrimStart([char]0xFEFF) | ConvertFrom-Json

  if (-not $SemAutoAtualizar -and -not $Captura -and (Update-Atualizador $manifesto)) {
    $PSBoundParameters['SemAutoAtualizar'] = $true
    & $PSCommandPath @PSBoundParameters
    exit $LASTEXITCODE
  }

  # a conferencia da pasta vem DEPOIS da auto-atualizacao: um atualizador antigo com regra velha se corrige sozinho
  if (-not ([IO.File]::Exists((Join-Path $PastaBot 'loader.lua')) -or [IO.File]::Exists((Join-Path $PastaBot '_Loader-Estrutura.lua')))) { throw "esta nao parece uma pasta do bot: $PastaBot" }

  if (-not $Automatico -and ($Reparar -or $Resposta -eq 'reparar' -or $Resposta -eq 'verificar')) {
    Invoke-Reparo $manifesto
    exit 0
  }

  if (-not $Automatico -and ($Recusados -or $Resposta -eq 'recusados')) {
    Invoke-Recusados $manifesto
    exit 0
  }

  if ((Get-Numero $manifesto.versao) -le (Get-Numero $script:Estado.versao)) {
    if ($Automatico) { exit 0 }
    if ($Resposta -or $Captura) {
      Show-Aviso "Seu bot já está na versão mais recente ($($script:Estado.versao))."
      exit 0
    }
    $botoes = @(, @('Reparar instalação', 'reparar'))
    $botoes += , @("Arquivos recusados ($(@(Get-PlanoRecusados $manifesto).Count))", 'recusados')
    if ($script:Estado.desfazer) { $botoes += , @('Desfazer última atualização', 'desfazer') }
    $botoes += , @('Fechar', 'fechar')
    $r = Show-Menu "Seu bot já está na versão mais recente ($($script:Estado.versao)).`r`n`r`nSe algo não funciona, 'Reparar instalação' confere todos os arquivos com o pacote e restaura o que estiver diferente." $botoes
    if ($r -eq 'reparar') { Invoke-Reparo $manifesto }
    elseif ($r -eq 'desfazer') { Undo-Ultima }
    elseif ($r -eq 'recusados') { Invoke-Recusados $manifesto }
    exit 0
  }

  $itens = @(Get-Plano $manifesto)
  if (-not $itens.Count) {   # nada desta versao se aplica a esta pasta
    $script:Estado.versao = $manifesto.versao
    Save-Estado
    if (-not $Automatico) { Show-Aviso "Nada a mudar no seu bot. Versão $($manifesto.versao) registrada." }
    exit 0
  }

  if ($Resposta) {
    $sim = $Marcar.Split(';'); $nao = $Desmarcar.Split(';')
    foreach ($i in $itens) {
      if ($sim -contains $i.caminho) { $i.marcado = $true }
      if ($nao -contains $i.caminho) { $i.marcado = $false }
    }
    $escolha = $Resposta
    $itens | ForEach-Object { Write-Output ("plano: {0} | {1} | opcional={2} marcado={3}" -f $_.acao, $_.caminho, $_.opcional, $_.marcado) }
  } else {
    $janela = New-Janela $manifesto $itens
    if ($Captura) {
      $janela.form.Show()
      [Windows.Forms.Application]::DoEvents()
      $imagem = New-Object Drawing.Bitmap($janela.form.Width, $janela.form.Height)
      $janela.form.DrawToBitmap($imagem, (New-Object Drawing.Rectangle(0, 0, $imagem.Width, $imagem.Height)))
      $imagem.Save($Captura)
      $janela.form.Close()
      exit 0
    }
    $r = $janela.form.ShowDialog()
    $escolha = switch ("$r") { 'Yes' { 'agora' } 'Ignore' { 'nunca' } 'Abort' { 'reparar' } default { 'depois' } }
    for ($n = 0; $n -lt $janela.opcionais.Count; $n++) { $janela.opcionais[$n].marcado = $janela.lista.GetItemChecked($n) }
  }

  switch ($escolha) {
    'agora' {
      $total = Install-Plano $manifesto $itens
      Show-Aviso "Bot atualizado para a versão $($manifesto.versao) ($total arquivos). Recarregue o bot no jogo."
    }
    'reparar' { Invoke-Reparo $manifesto }
    'nunca' {
      $script:Estado.naoPerguntar = $true
      Save-Estado
      Show-Aviso "Não vou perguntar mais. Para atualizar, abra 'Verificar Atualizacoes' na pasta do bot."
    }
    default {
      if (-not $Automatico) { break }
      $script:Estado.lembrarApos = (Get-Date).AddHours(20).ToString('s')
      Save-Estado
    }
  }
  exit 0
} catch {
  if ($Automatico) { exit 0 }   # sem internet ou erro: nunca atrapalha quem so quer jogar
  Show-Aviso "Não foi possível verificar ou atualizar.`r`n$($_.Exception.Message)"
  exit 1
}
