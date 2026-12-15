const content = document.querySelector('#privacy-content');
fetch('privacy-content.json')
  .then((response) => {
    if (!response.ok) throw new Error('policy');
    return response.json();
  })
  .then((policy) => {
    document.querySelector('#version').textContent = policy.version;
    for (const section of policy.sections) {
      const heading = document.createElement('h2');
      heading.textContent = section.title;
      content.append(heading);
      for (const paragraph of section.paragraphs) {
        const body = document.createElement('p');
        body.textContent = paragraph;
        content.append(body);
      }
    }
  })
  .catch(() => { content.textContent = 'La política todavía no está disponible.'; });
