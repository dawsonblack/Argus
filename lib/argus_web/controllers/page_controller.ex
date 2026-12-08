defmodule ArgusWeb.PageController do
  use ArgusWeb, :controller

  def home(conn, _params), do: redirect(conn, to: ~p"/homes")
end
