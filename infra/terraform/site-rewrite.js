function handler(event) {
  var request = event.request;
  var uri = request.uri;

  if (uri !== "/" && !uri.includes(".")) {
    if (uri.endsWith("/")) {
      uri = uri.slice(0, -1);
    }
    request.uri = uri + ".html";
  }

  return request;
}
